-- SISTEMA DE VENTAS DE BOLICHE
-- Trabajo Final Integrador · Programación II
--
-- Contenido:
--   0. Base de datos, login prog2 y permisos
--   1. Esquema: 6 tablas con constraints
--   2. Indices
--   3. Datos de prueba (seed)
--   4. Triggers (3)
--   5. Procedimientos almacenados (7) · todos con prefijo usp_
--   6. Vistas (2)
--
-- Convenciones:
--   - Codigos de error propios: desde 50001 (THROW)
--   - Dinero: DECIMAL(12,2)
--   - Timestamps: DATETIME2
--   - Items de venta: JSON parseado con OPENJSON


-- Necesario para los indices filtrados (los CREATE INDEX ... WHERE ...).
-- SSMS deja esta opcion prendida por defecto, pero sqlcmd no, asi que sin
-- esta linea el script falla al correrlo desde la linea de comandos.
SET QUOTED_IDENTIFIER ON;
GO


-- =====================================================================
-- 0. BASE DE DATOS, LOGIN Y PERMISOS
-- Hace que el script sea autosuficiente: se puede correr en una maquina
-- limpia, sin crear nada a mano antes.
-- =====================================================================

-- 0.1 Crear la base solo si todavia no existe.
-- Va dentro de un EXEC porque CREATE DATABASE tiene que ser la unica
-- sentencia de su lote y no se puede escribir adentro de un IF.
IF DB_ID('Boliche.RobertBertinoSuarez') IS NULL
    EXEC ('CREATE DATABASE [Boliche.RobertBertinoSuarez]');
GO

-- 0.2 Crear el login a nivel servidor, solo si no existe.
-- Si ya existe no se modifica, porque el mismo login puede estar en uso
-- por otros trabajos de la materia.
-- Contrasena en una instalacion nueva: Prog2.2026 (la misma de la catedra).
-- CHECK_POLICY = OFF para que el script funcione igual en cualquier maquina,
-- sin depender de la politica de contrasenas de Windows de cada una.
IF NOT EXISTS (SELECT 1 FROM sys.server_principals WHERE name = 'prog2')
    CREATE LOGIN prog2 WITH PASSWORD = 'Prog2.2026',
                            CHECK_POLICY = OFF,
                            DEFAULT_DATABASE = [Boliche.RobertBertinoSuarez];
GO

-- 0.3 De aca en adelante, todo corre dentro de la base del proyecto.
USE [Boliche.RobertBertinoSuarez];
GO

-- 0.4 Dar de alta el login como usuario de esta base y darle permisos:
-- leer y escribir las tablas, y ejecutar los procedimientos almacenados.
IF NOT EXISTS (SELECT 1 FROM sys.database_principals WHERE name = 'prog2')
    CREATE USER prog2 FOR LOGIN prog2;
GO

ALTER ROLE db_datareader ADD MEMBER prog2;
ALTER ROLE db_datawriter ADD MEMBER prog2;
GRANT EXECUTE TO prog2;
GO


-- 0.5 Limpieza: borra lo anterior para que el script se pueda correr
-- de nuevo sobre una base ya cargada sin que falle.
DROP VIEW IF EXISTS v_ventas_detalle;
DROP VIEW IF EXISTS v_caja_resumen;
DROP PROCEDURE IF EXISTS usp_registrar_venta;
DROP PROCEDURE IF EXISTS usp_anular_venta;
DROP PROCEDURE IF EXISTS usp_cerrar_caja;
DROP PROCEDURE IF EXISTS usp_abrir_caja;
DROP PROCEDURE IF EXISTS usp_resumen_recaudacion;
DROP PROCEDURE IF EXISTS usp_buscar_ventas;
DROP PROCEDURE IF EXISTS usp_listar_barras;
DROP PROCEDURE IF EXISTS usp_guardar_barra;
DROP PROCEDURE IF EXISTS usp_cambiar_estado_barra;
DROP PROCEDURE IF EXISTS usp_asignar_cajeros;
DROP PROCEDURE IF EXISTS usp_cambiar_estado_entrada;
-- Limpiar SPs viejos con prefijo sp_ si quedaron
DROP PROCEDURE IF EXISTS sp_registrar_venta;
DROP PROCEDURE IF EXISTS sp_anular_venta;
DROP PROCEDURE IF EXISTS sp_cerrar_caja;
DROP PROCEDURE IF EXISTS sp_abrir_caja;
DROP PROCEDURE IF EXISTS sp_resumen_recaudacion;
IF TYPE_ID('tipo_items_venta') IS NOT NULL DROP TYPE tipo_items_venta;
DROP TABLE IF EXISTS usuario_barra;
DROP TABLE IF EXISTS venta_item;
DROP TABLE IF EXISTS venta;
DROP TABLE IF EXISTS caja;
DROP TABLE IF EXISTS entrada;
DROP TABLE IF EXISTS producto;
DROP TABLE IF EXISTS usuario;
DROP TABLE IF EXISTS barra;
GO

-- =====================================================================
-- 1. ESQUEMA
-- Las 6 tablas con sus claves foraneas y sus CHECK.
-- Las reglas que no se pueden saltear viven aca.
-- =====================================================================

-- 1.0 barra
-- Las barras del local. Antes 'general' y 'vip' eran dos palabras escritas
-- a mano en cuatro tablas distintas: no habia forma de tener dos barras
-- generales, ni de que un local le pusiera a la suya el nombre que quisiera.
-- Ahora cada local carga las que tenga.
--
-- tipo no es el nombre sino el nivel de acceso, y sigue siendo uno de dos
-- porque de eso dependen las entradas: una entrada vip sirve en CUALQUIER
-- barra de tipo vip, no en una barra puntual.
CREATE TABLE barra (
    id      INT            IDENTITY(1,1) PRIMARY KEY,
    nombre  NVARCHAR(50)   NOT NULL,
    tipo    VARCHAR(10)    NOT NULL,
    activa  BIT            NOT NULL DEFAULT 1,
    CONSTRAINT uq_barra_nombre UNIQUE (nombre),
    CONSTRAINT chk_barra_tipo  CHECK (tipo IN ('general','vip'))
);
GO

-- 1.1 usuario
CREATE TABLE usuario (
    id         INT             IDENTITY(1,1) PRIMARY KEY,
    nombre     NVARCHAR(100)   NOT NULL,              -- como se lo muestra en pantalla
    usuario    VARCHAR(50)     NOT NULL,              -- con esto entra al sistema
    pin_hash   VARCHAR(255)    NOT NULL,              -- scrypt$<sal>$<hash>, nunca la contrasena
    rol        VARCHAR(20)     NOT NULL,
    activo     BIT             NOT NULL DEFAULT 1,
    creado_en  DATETIME2       NOT NULL DEFAULT SYSDATETIME(),
    -- Dos personas no pueden entrar con el mismo nombre de usuario. Sin
    -- esto, al dar de alta un cajero nuevo con un usuario que ya existe la
    -- base lo acepta, y despues esa persona entra como otra sin que salte
    -- ningun error: sus ventas quedan en la caja equivocada.
    CONSTRAINT uq_usuario_login  UNIQUE (usuario),
    CONSTRAINT chk_usuario_rol   CHECK (rol   IN ('admin','cajero'))
);
GO

-- 1.2 producto
CREATE TABLE producto (
    id         INT             IDENTITY(1,1) PRIMARY KEY,
    nombre     NVARCHAR(100)   NOT NULL,
    sabor      NVARCHAR(50)    NOT NULL DEFAULT '',
    tamanio    NVARCHAR(50)    NOT NULL DEFAULT '',
    categoria  NVARCHAR(50)    NOT NULL,
    precio     DECIMAL(12,2)   NOT NULL,
    stock      INT             NOT NULL DEFAULT 0,
    barra_id   INT             NOT NULL,              -- cada barra tiene su propio stock
    activo     BIT             NOT NULL DEFAULT 1,
    CONSTRAINT chk_producto_precio CHECK (precio >= 0),
    CONSTRAINT chk_producto_stock  CHECK (stock  >= 0),
    CONSTRAINT fk_producto_barra   FOREIGN KEY (barra_id) REFERENCES barra(id),
    CONSTRAINT uq_producto UNIQUE (nombre, sabor, tamanio, barra_id)
);
GO

-- 1.3 entrada (ahora con 4 estados posibles)
CREATE TABLE entrada (
    id                INT             IDENTITY(1,1) PRIMARY KEY,
    codigo            VARCHAR(50)     NOT NULL UNIQUE,
    tipo_acceso       VARCHAR(10)     NOT NULL,
    monto_consumible  DECIMAL(12,2)   NOT NULL,
    saldo_actual      DECIMAL(12,2)   NOT NULL,
    estado            VARCHAR(10)     NOT NULL DEFAULT 'activa',
    creada_en         DATETIME2       NOT NULL DEFAULT SYSDATETIME(),
    CONSTRAINT chk_entrada_tipo   CHECK (tipo_acceso IN ('general','vip')),
    CONSTRAINT chk_entrada_monto  CHECK (monto_consumible >= 0),
    CONSTRAINT chk_entrada_saldo  CHECK (saldo_actual     >= 0),
    CONSTRAINT chk_entrada_tope   CHECK (saldo_actual <= monto_consumible),
    CONSTRAINT chk_entrada_estado CHECK (estado IN ('activa','consumida','caducada','anulada'))
);
GO

-- 1.4 caja (sin efectivo_declarado ni diferencia; con total_vendido)
CREATE TABLE caja (
    id             INT             IDENTITY(1,1) PRIMARY KEY,
    barra_id       INT             NOT NULL,
    cajero_id      INT             NOT NULL,
    fecha          DATE            NOT NULL,
    abierta_en     DATETIME2       NOT NULL DEFAULT SYSDATETIME(),
    cerrada_en     DATETIME2       NULL,
    fondo_inicial  DECIMAL(12,2)   NOT NULL,
    total_vendido  DECIMAL(12,2)   NOT NULL DEFAULT 0,
    estado         VARCHAR(10)     NOT NULL DEFAULT 'abierta',
    CONSTRAINT fk_caja_usuario FOREIGN KEY (cajero_id) REFERENCES usuario(id),
    CONSTRAINT fk_caja_barra   FOREIGN KEY (barra_id)  REFERENCES barra(id),
    CONSTRAINT chk_caja_fondo   CHECK (fondo_inicial >= 0),
    CONSTRAINT chk_caja_total   CHECK (total_vendido >= 0),
    CONSTRAINT chk_caja_estado  CHECK (estado IN ('abierta','cerrada')),
    CONSTRAINT chk_caja_horario CHECK (cerrada_en IS NULL OR cerrada_en >= abierta_en)
);
GO

-- 1.5 venta
CREATE TABLE venta (
    id           INT             IDENTITY(1,1) PRIMARY KEY,
    caja_id      INT             NOT NULL,
    entrada_id   INT             NULL,
    medio_pago   VARCHAR(20)     NOT NULL,
    cuotas       INT             NULL,
    total        DECIMAL(12,2)   NOT NULL,
    estado       VARCHAR(10)     NOT NULL DEFAULT 'pagada',
    anulada_por  INT             NULL,
    creada_en    DATETIME2       NOT NULL DEFAULT SYSDATETIME(),
    CONSTRAINT fk_venta_caja     FOREIGN KEY (caja_id)     REFERENCES caja(id),
    CONSTRAINT fk_venta_entrada  FOREIGN KEY (entrada_id)  REFERENCES entrada(id),
    CONSTRAINT fk_venta_anulante FOREIGN KEY (anulada_por) REFERENCES usuario(id),
    CONSTRAINT chk_venta_medio  CHECK (medio_pago IN ('efectivo','debito','credito','qr','entrada')),
    CONSTRAINT chk_venta_total  CHECK (total >= 0),
    CONSTRAINT chk_venta_cuotas CHECK (cuotas IS NULL OR cuotas >= 1),
    CONSTRAINT chk_venta_estado CHECK (estado IN ('pagada','anulada')),
    CONSTRAINT chk_venta_entrada_coherente CHECK (
        (medio_pago =  'entrada' AND entrada_id IS NOT NULL) OR
        (medio_pago <> 'entrada' AND entrada_id IS NULL)
    ),
    CONSTRAINT chk_venta_credito_coherente CHECK (
        (medio_pago =  'credito' AND cuotas IS NOT NULL) OR
        (medio_pago <> 'credito' AND cuotas IS NULL)
    ),
    CONSTRAINT chk_venta_anulada_coherente CHECK (
        (estado =  'anulada' AND anulada_por IS NOT NULL) OR
        (estado <> 'anulada' AND anulada_por IS NULL)
    )
);
GO

-- 1.6 venta_item
CREATE TABLE venta_item (
    id               INT             IDENTITY(1,1) PRIMARY KEY,
    venta_id         INT             NOT NULL,
    producto_id      INT             NOT NULL,
    producto_nombre  NVARCHAR(100)   NOT NULL DEFAULT '',
    cantidad         INT             NOT NULL,
    precio_unitario  DECIMAL(12,2)   NOT NULL,
    subtotal         DECIMAL(12,2)   NOT NULL,
    CONSTRAINT fk_item_venta    FOREIGN KEY (venta_id)    REFERENCES venta(id) ON DELETE CASCADE,
    CONSTRAINT fk_item_producto FOREIGN KEY (producto_id) REFERENCES producto(id),
    CONSTRAINT chk_item_cantidad CHECK (cantidad > 0),
    CONSTRAINT chk_item_precio   CHECK (precio_unitario >= 0),
    CONSTRAINT chk_item_subtotal CHECK (subtotal = cantidad * precio_unitario),
    CONSTRAINT uq_venta_item UNIQUE (venta_id, producto_id)
);
GO

-- 1.7 usuario_barra
-- En que barras puede trabajar cada persona.
--
-- Antes usuario tenia una sola columna barra_id: o una barra, o todas. En
-- una noche de boliche eso no alcanza: se corta una barra, alguien cubre
-- dos, entra un cajero de refuerzo. Por eso es una tabla aparte, donde una
-- persona puede figurar en las barras que haga falta.
--
-- REGLA IMPORTANTE, y se mira DESDE LA BARRA, no desde la persona:
--   una barra SIN NADIE anotado la puede abrir cualquiera
--   una barra CON gente anotada solo la abre esa gente
--
-- Anotar a Juan en la barra de arriba no lo deja afuera de las demas que
-- esten libres: le reserva esa, no lo encierra. De fabrica no hay ninguna
-- fila aca, asi que de arranque el sistema no le discute una caja a nadie.
--
-- Los admin no se anotan nunca: abren cualquier barra, este quien este en
-- la lista. Por eso esta tabla guarda cajeros y nada mas.
CREATE TABLE usuario_barra (
    usuario_id INT NOT NULL,
    barra_id   INT NOT NULL,
    CONSTRAINT pk_usuario_barra PRIMARY KEY (usuario_id, barra_id),
    CONSTRAINT fk_ub_usuario FOREIGN KEY (usuario_id) REFERENCES usuario(id) ON DELETE CASCADE,
    CONSTRAINT fk_ub_barra   FOREIGN KEY (barra_id)   REFERENCES barra(id)   ON DELETE CASCADE
);
GO


-- =====================================================================
-- 2. INDICES
-- Los tres con WHERE son indices filtrados: solo indexan las filas
-- que cumplen la condicion. Por eso el script necesita
-- SET QUOTED_IDENTIFIER ON al principio.
-- =====================================================================

CREATE INDEX idx_caja_estado_abierta ON caja(estado)       WHERE estado = 'abierta';
CREATE INDEX idx_venta_caja          ON venta(caja_id);
CREATE INDEX idx_venta_creada        ON venta(creada_en);
CREATE INDEX idx_venta_item_venta    ON venta_item(venta_id);
CREATE INDEX idx_producto_barra      ON producto(barra_id) WHERE activo = 1;
CREATE INDEX idx_entrada_activa      ON entrada(estado)    WHERE estado = 'activa';
GO

-- Antes la tabla caja llevaba UNIQUE (barra, fecha): una sola caja por barra
-- por noche. Eso tambien impedia el cambio de turno, porque si a las cuatro
-- de la manana entraba otro cajero no habia forma de abrirle su propia caja.
--
-- Lo reemplaza este indice unico filtrado: lo unico que no se permite es que
-- una barra tenga DOS cajas abiertas a la vez. Cerrada la primera, se puede
-- abrir otra la misma noche.
CREATE UNIQUE INDEX uq_caja_abierta  ON caja(barra_id)     WHERE estado = 'abierta';
GO



-- =====================================================================
-- 3. DATOS DE PRUEBA (SEED)
-- Datos realistas en pesos argentinos, listos para la demo:
-- incluye una caja abierta para hoy, asi se puede cobrar enseguida.
-- =====================================================================

-- Las contrasenas NO se guardan. Lo que se guarda es el resultado de pasarlas
-- por scrypt, que no se puede dar vuelta (ver back/services/password.js).
-- Para generar un hash nuevo:  node -e "console.log(require('./back/services/password').hashear('loquesea'))"
--
--   usuario     contrasena   rol      barra
--   boliche     1234         admin    todas
--   cajero      1234         cajero   General
--   cajerovip   5678         cajero   VIP
-- Dos barras de ejemplo. Un local con tres generales carga tres filas aca y
-- no hay que tocar ni una linea de codigo.
INSERT INTO barra (nombre, tipo) VALUES
    (N'General', 'general'),
    (N'VIP',     'vip');
GO

-- Los id los genera la base con IDENTITY, asi que se los busca por nombre en
-- vez de escribir 1 y 2 a mano y rezar que salgan en ese orden.
DECLARE @general INT = (SELECT id FROM barra WHERE nombre = N'General');
DECLARE @vip     INT = (SELECT id FROM barra WHERE nombre = N'VIP');

INSERT INTO usuario (nombre, usuario, pin_hash, rol) VALUES
    (N'Admin',   'boliche',   'scrypt$def5a2d21b310de4dd98867290b5f617$3afcd8f5d10141dbd0f990f976ffbfdf80665aa45e6fa9359bfb4db0044474bd', 'admin'),
    (N'Juan',    'cajero',    'scrypt$b1e085b5d8ab5a90f79fed1bf55118d4$e32b67c41a3ca4529f129ed6d27bee27a56d070d0565ea66ea88dc763381f5b8', 'cajero'),
    (N'Micaela', 'cajerovip', 'scrypt$8cbcd4e27c17468891d698e531242247$e496c420402c448b14901da8772bc5fbbf0b5052415023f86ec1fbf851611eba', 'cajero');

-- A proposito el seed NO anota a nadie en usuario_barra: de arranque los
-- tres pueden abrir cualquier barra. Anotar a alguien es achicarle el
-- permiso, y eso se hace desde la pantalla de barras cuando haga falta.

INSERT INTO producto (nombre, sabor, tamanio, categoria, precio, stock, barra_id) VALUES
    (N'Fernet con Coca',   '', '400 ml', N'tragos',       4500, 200, @general),
    (N'Vodka con Speed',   '', '400 ml', N'tragos',       5000, 150, @general),
    (N'Gancia con Sprite', '', '400 ml', N'tragos',       4000, 150, @general),
    (N'Cerveza Quilmes',   '', '473 ml', N'cerveza',      3500, 300, @general),
    (N'Red Bull',          '', '250 ml', N'energizante',  3800,  80, @general),
    (N'Agua mineral',      '', '500 ml', N'sin alcohol',  2000, 100, @general);

INSERT INTO producto (nombre, sabor, tamanio, categoria, precio, stock, barra_id) VALUES
    (N'Smirnoff',           N'Manzana', '750 ml', N'botella',    25000, 20, @vip),
    (N'Smirnoff',           N'Durazno', '750 ml', N'botella',    25000, 20, @vip),
    (N'Absolut',            N'Natural', '750 ml', N'botella',    35000, 15, @vip),
    (N'Chivas Regal',       '',         '750 ml', N'whisky',     85000, 10, @vip),
    (N'Champagne Chandon',  '',         '750 ml', N'espumante',  45000, 15, @vip);

INSERT INTO entrada (codigo, tipo_acceso, monto_consumible, saldo_actual) VALUES
    ('ENT-GEN-0001', 'general', 15000, 15000),
    ('ENT-GEN-0002', 'general', 15000, 15000),
    ('ENT-GEN-0003', 'general', 15000, 15000),
    ('ENT-VIP-0001', 'vip',     15000, 15000),
    ('ENT-VIP-0002', 'vip',     15000, 15000);

INSERT INTO caja (barra_id, cajero_id, fecha, fondo_inicial) VALUES
    (@general, 2, CAST(GETDATE() AS DATE), 20000),
    (@vip,     3, CAST(GETDATE() AS DATE), 20000);
GO




-- =====================================================================
-- 4. TRIGGERS
-- Mantienen el stock, el saldo de las entradas y el total de la caja
-- sincronizados solos. Ninguna de estas cuentas la hace el JavaScript.
-- =====================================================================

-- 4.1 Al insertar venta_item: autocompleta nombre y descuenta stock
CREATE OR ALTER TRIGGER trg_venta_item_insert
ON venta_item
AFTER INSERT
AS
BEGIN
    SET NOCOUNT ON;

    -- El stock se valida ANTES de descontarlo. La tabla producto tiene un
    -- CHECK (stock >= 0): si descontaramos primero, esa restriccion cortaria
    -- la operacion con un error generico en ingles y nunca se llegaria al
    -- THROW con nuestro codigo 50001.
    IF EXISTS (
        SELECT 1
          FROM producto p
          JOIN (SELECT producto_id, SUM(cantidad) AS cantidad
                  FROM inserted
                 GROUP BY producto_id) i ON i.producto_id = p.id
         WHERE p.stock < i.cantidad
    )
        THROW 50001, 'Stock insuficiente para alguno de los productos', 1;

    UPDATE vi
       SET vi.producto_nombre = p.nombre
      FROM venta_item vi
      JOIN inserted i ON i.id = vi.id
      JOIN producto  p ON p.id = i.producto_id
     WHERE vi.producto_nombre = '';

    UPDATE p
       SET p.stock = p.stock - i.cantidad
      FROM producto p
      JOIN inserted i ON i.producto_id = p.id;
END
GO

-- 4.2 Al insertar venta: valida caja/entrada, descuenta saldo, suma total_vendido
--     y si la entrada queda en 0 la pasa automaticamente a 'consumida'
CREATE OR ALTER TRIGGER trg_venta_insert
ON venta
AFTER INSERT
AS
BEGIN
    SET NOCOUNT ON;

    IF EXISTS (
        SELECT 1 FROM inserted i
          JOIN caja c ON c.id = i.caja_id
         WHERE c.estado = 'cerrada'
    )
        THROW 50002, 'La caja seleccionada esta cerrada o no existe', 1;

    IF EXISTS (
        SELECT 1 FROM inserted i
          JOIN caja    c ON c.id = i.caja_id
          JOIN barra   b ON b.id = c.barra_id
          JOIN entrada e ON e.id = i.entrada_id
         WHERE i.entrada_id IS NOT NULL
           -- Se compara contra el TIPO de la barra, no contra una barra
           -- puntual: una entrada vip sirve en cualquier barra vip del local.
           AND (b.tipo <> e.tipo_acceso
                OR e.estado <> 'activa'
                OR e.saldo_actual < i.total)
    )
        THROW 50003, 'Entrada invalida: tipo no coincide con la barra, no esta activa o no tiene saldo', 1;

    UPDATE e
       SET e.saldo_actual = e.saldo_actual - i.total
      FROM entrada e
      JOIN inserted i ON i.entrada_id = e.id
     WHERE i.entrada_id IS NOT NULL;

    -- Transicion automatica a 'consumida' si la entrada quedo en 0
    UPDATE entrada
       SET estado = 'consumida'
     WHERE id IN (SELECT entrada_id FROM inserted WHERE entrada_id IS NOT NULL)
       AND saldo_actual = 0
       AND estado = 'activa';

    -- Actualizar total_vendido de la caja
    UPDATE c
       SET c.total_vendido = c.total_vendido + i.total
      FROM caja c
      JOIN inserted i ON i.caja_id = c.id;
END
GO

-- 4.3 Al anular una venta: devuelve stock y saldo, resta de total_vendido
CREATE OR ALTER TRIGGER trg_venta_anular
ON venta
AFTER UPDATE
AS
BEGIN
    SET NOCOUNT ON;

    IF NOT UPDATE(estado) RETURN;

    -- Devolver stock
    UPDATE p
       SET p.stock = p.stock + vi.cantidad
      FROM producto p
      JOIN venta_item vi ON vi.producto_id = p.id
      JOIN inserted i    ON i.id = vi.venta_id
      JOIN deleted  d    ON d.id = i.id
     WHERE d.estado = 'pagada' AND i.estado = 'anulada';

    -- Devolver saldo a la entrada y, si tenia saldo > 0, volverla a 'activa'
    UPDATE e
       SET e.saldo_actual = e.saldo_actual + i.total,
           e.estado = CASE WHEN e.estado = 'consumida' THEN 'activa' ELSE e.estado END
      FROM entrada e
      JOIN inserted i ON i.entrada_id = e.id
      JOIN deleted  d ON d.id = i.id
     WHERE d.estado = 'pagada'
       AND i.estado = 'anulada'
       AND i.entrada_id IS NOT NULL;

    -- Restar de total_vendido de la caja
    UPDATE c
       SET c.total_vendido = c.total_vendido - i.total
      FROM caja c
      JOIN inserted i ON i.caja_id = c.id
      JOIN deleted  d ON d.id = i.id
     WHERE d.estado = 'pagada' AND i.estado = 'anulada';
END
GO


-- ================================================================
-- 5. PROCEDIMIENTOS ALMACENADOS
-- ================================================================

-- 5.1 Abrir caja
CREATE OR ALTER PROCEDURE usp_abrir_caja
    @cajero_id      INT,
    @barra_id       INT,
    @fondo_inicial  DECIMAL(12,2),
    @caja_id        INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    BEGIN TRY
        BEGIN TRANSACTION;

        IF NOT EXISTS (SELECT 1 FROM barra WHERE id = @barra_id AND activa = 1)
            THROW 50021, 'La barra no existe o no esta activa', 1;

        DECLARE @rol VARCHAR(20);
        SELECT @rol = rol FROM usuario WHERE id = @cajero_id AND activo = 1;

        IF @rol IS NULL
            THROW 50006, 'El cajero no existe o esta dado de baja', 1;

        -- El permiso se mira DESDE LA BARRA, no desde la persona:
        --   barra sin nadie anotado  -> la abre cualquiera
        --   barra con gente anotada  -> solo esa gente
        --
        -- Asi, anotar a Juan en una barra no lo deja afuera de las demas que
        -- esten libres. En una noche eso importa: alguien tiene que poder
        -- cubrir otra barra sin que nadie vaya a tocar la configuracion.
        --
        -- El admin queda SIEMPRE afuera de esta regla. Es el que destraba la
        -- noche cuando algo se complica, asi que no puede quedar el mismo
        -- encerrado por una lista que el cargo. Su autoridad ya esta atada a
        -- su contrasena: sin ella no entra al sistema, y para anular una
        -- venta se la vuelven a pedir.
        IF @rol <> 'admin'
           AND EXISTS (SELECT 1 FROM usuario_barra WHERE barra_id = @barra_id)
           AND NOT EXISTS (SELECT 1 FROM usuario_barra
                            WHERE barra_id = @barra_id AND usuario_id = @cajero_id)
            THROW 50006, 'Esta barra tiene gente anotada y el cajero no esta en la lista', 1;

        -- Lo unico prohibido es que una barra tenga dos cajas abiertas a la
        -- vez. Cerrada la anterior se puede abrir otra la misma noche: eso
        -- es el cambio de turno, que el viejo UNIQUE (barra, fecha) no dejaba.
        IF EXISTS (
            SELECT 1 FROM caja
             WHERE barra_id = @barra_id AND estado = 'abierta'
        )
            THROW 50007, 'Esta barra ya tiene una caja abierta', 1;

        INSERT INTO caja (barra_id, cajero_id, fecha, fondo_inicial)
        VALUES (@barra_id, @cajero_id, CAST(GETDATE() AS DATE), @fondo_inicial);

        SET @caja_id = SCOPE_IDENTITY();

        COMMIT;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK;
        THROW;
    END CATCH
END
GO

-- 5.2 Cerrar caja (cambio de estado abierta -> cerrada, no se puede reabrir)
CREATE OR ALTER PROCEDURE usp_cerrar_caja
    @caja_id  INT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    BEGIN TRY
        BEGIN TRANSACTION;

        DECLARE @estado VARCHAR(10);
        SELECT @estado = estado FROM caja WHERE id = @caja_id;

        IF @estado IS NULL
            THROW 50008, 'La caja no existe', 1;

        IF @estado = 'cerrada'
            THROW 50009, 'La caja ya esta cerrada y no se puede reabrir', 1;

        UPDATE caja
           SET cerrada_en = SYSDATETIME(),
               estado = 'cerrada'
         WHERE id = @caja_id;

        COMMIT;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK;
        THROW;
    END CATCH
END
GO


CREATE OR ALTER PROCEDURE usp_registrar_venta
    @caja_id         INT,
    @medio_pago      VARCHAR(20),
    @cuotas          INT = NULL,
    @codigo_entrada  VARCHAR(50) = NULL,
    @items_json      NVARCHAR(MAX),
    @venta_id        INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    BEGIN TRY
        BEGIN TRANSACTION;

        DECLARE @entrada_id INT = NULL,
                @total      DECIMAL(12,2);

        -- Validar caja abierta
        IF NOT EXISTS (SELECT 1 FROM caja WHERE id = @caja_id AND estado = 'abierta')
            THROW 50002, 'La caja no existe o esta cerrada', 1;

        -- Coherencia entre el medio de pago y los datos que lo acompanan.
        -- La tabla venta ya exige estas dos combinaciones con un CHECK, pero
        -- las validamos aca para devolver un codigo propio en vez de dejar
        -- que salte la restriccion con un error generico en ingles.
        IF @medio_pago = 'credito' AND @cuotas IS NULL
            THROW 50004, 'El pago con credito necesita la cantidad de cuotas', 1;

        IF @medio_pago = 'entrada' AND @codigo_entrada IS NULL
            THROW 50005, 'El pago con entrada necesita el codigo de la entrada', 1;

        -- Resolver entrada si vino el codigo
        IF @codigo_entrada IS NOT NULL
        BEGIN
            SELECT @entrada_id = id FROM entrada WHERE codigo = @codigo_entrada;
            IF @entrada_id IS NULL
                THROW 50011, 'Codigo de entrada no encontrado', 1;
        END

        -- Parsear items del JSON
        DECLARE @items TABLE (producto_id INT, cantidad INT);
        INSERT INTO @items (producto_id, cantidad)
        SELECT producto_id, cantidad
          FROM OPENJSON(@items_json)
          WITH (
              producto_id INT '$.producto_id',
              cantidad    INT '$.cantidad'
          );

        IF NOT EXISTS (SELECT 1 FROM @items)
            THROW 50010, 'La venta no tiene items', 1;

        IF EXISTS (SELECT 1 FROM @items WHERE cantidad <= 0 OR producto_id IS NULL)
            THROW 50010, 'Hay items con cantidad invalida', 1;

        -- Calcular total desde la BD (nunca desde el cliente)
        SELECT @total = SUM(p.precio * i.cantidad)
          FROM @items i
          JOIN producto p ON p.id = i.producto_id;

        IF @total IS NULL OR @total <= 0
            THROW 50010, 'Items invalidos', 1;

        -- Insertar cabecera (los triggers validan caja/entrada y actualizan saldo+total_vendido)
        INSERT INTO venta (caja_id, entrada_id, medio_pago, cuotas, total)
        VALUES (@caja_id, @entrada_id, @medio_pago, @cuotas, @total);

        SET @venta_id = SCOPE_IDENTITY();

        -- Insertar lineas (el trigger descuenta stock y copia el nombre)
        INSERT INTO venta_item (venta_id, producto_id, cantidad, precio_unitario, subtotal)
        SELECT @venta_id, i.producto_id, i.cantidad, p.precio, p.precio * i.cantidad
          FROM @items i
          JOIN producto p ON p.id = i.producto_id;

        COMMIT;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK;
        THROW;
    END CATCH
END
GO

-- 5.4 Anular venta (requiere admin + PIN)
CREATE OR ALTER PROCEDURE usp_anular_venta
    @venta_id     INT,
    @anulada_por  INT,
    @pin_hash     VARCHAR(255)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    BEGIN TRY
        BEGIN TRANSACTION;

        IF NOT EXISTS (
            SELECT 1 FROM usuario
             WHERE id = @anulada_por AND activo = 1
               AND rol = 'admin' AND pin_hash = @pin_hash
        )
            THROW 50012, 'No autorizado para anular', 1;

        IF NOT EXISTS (SELECT 1 FROM venta WHERE id = @venta_id AND estado = 'pagada')
            THROW 50013, 'La venta no existe o ya esta anulada', 1;

        UPDATE venta
           SET estado = 'anulada',
               anulada_por = @anulada_por
         WHERE id = @venta_id;

        COMMIT;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK;
        THROW;
    END CATCH
END
GO

CREATE OR ALTER PROCEDURE usp_resumen_recaudacion
    @caja_id INT = NULL
AS
BEGIN
    SET NOCOUNT ON;

    -- Total general
    SELECT
        ISNULL(SUM(total), 0) AS total_recaudado,
        COUNT(*)              AS cantidad_ventas
      FROM venta
     WHERE estado = 'pagada'
       AND (@caja_id IS NULL OR caja_id = @caja_id);

    -- Desglose por medio de pago
    SELECT
        medio_pago,
        COUNT(*)   AS cantidad_ventas,
        SUM(total) AS recaudacion
      FROM venta
     WHERE estado = 'pagada'
       AND (@caja_id IS NULL OR caja_id = @caja_id)
     GROUP BY medio_pago
     ORDER BY SUM(total) DESC;
END
GO

-- 5.8 Listar las barras del local
-- Con @solo_activas = 1 (lo normal) devuelve lo que necesitan los selectores.
-- Con 0 devuelve tambien las cortadas y, en un segundo recordset, quien esta
-- anotado en que barra: eso es lo que consume la pantalla de barras.
CREATE OR ALTER PROCEDURE usp_listar_barras
    @solo_activas BIT = 1
AS
BEGIN
    SET NOCOUNT ON;

    SELECT b.id, b.nombre, b.tipo, b.activa,
           (SELECT COUNT(*) FROM caja c
             WHERE c.barra_id = b.id AND c.estado = 'abierta')    AS cajas_abiertas,
           (SELECT COUNT(*) FROM producto p
             WHERE p.barra_id = b.id AND p.activo = 1)            AS productos,
           (SELECT COUNT(*) FROM usuario_barra ub
             WHERE ub.barra_id = b.id)                            AS cajeros_anotados
      FROM barra b
     WHERE (@solo_activas = 0 OR b.activa = 1)
     ORDER BY b.activa DESC, b.tipo, b.nombre;

    IF @solo_activas = 0
        -- Solo cajeros: los admin abren cualquier barra sin anotarse, asi
        -- que ponerlos en la lista seria mentirle a quien mira la pantalla.
        -- LEFT JOIN para que el cajero sin ninguna barra igual aparezca.
        SELECT u.id AS usuario_id, u.nombre, u.usuario, u.rol, ub.barra_id
          FROM usuario u
          LEFT JOIN usuario_barra ub ON ub.usuario_id = u.id
         WHERE u.activo = 1 AND u.rol = 'cajero'
         ORDER BY u.nombre;
END
GO

-- 5.9 Alta y edicion de una barra
-- Sin @barra_id es un alta; con @barra_id edita la que ya existe.
CREATE OR ALTER PROCEDURE usp_guardar_barra
    @barra_id       INT = NULL,
    @nombre         NVARCHAR(50),
    @tipo           VARCHAR(10),
    @id_resultante  INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    BEGIN TRY
        BEGIN TRANSACTION;

        SET @nombre = LTRIM(RTRIM(@nombre));

        IF @nombre = N''
            THROW 50023, 'La barra necesita un nombre', 1;

        IF @tipo NOT IN ('general','vip')
            THROW 50023, 'El tipo de barra tiene que ser general o vip', 1;

        -- El UNIQUE de la tabla ya lo impide, pero el error que tira SQL
        -- Server es ilegible. Mejor avisar con una frase que se entienda.
        IF EXISTS (SELECT 1 FROM barra
                    WHERE nombre = @nombre
                      AND (@barra_id IS NULL OR id <> @barra_id))
            THROW 50022, 'Ya hay una barra con ese nombre', 1;

        IF @barra_id IS NULL
        BEGIN
            INSERT INTO barra (nombre, tipo) VALUES (@nombre, @tipo);
            SET @id_resultante = SCOPE_IDENTITY();
        END
        ELSE
        BEGIN
            IF NOT EXISTS (SELECT 1 FROM barra WHERE id = @barra_id)
                THROW 50021, 'La barra no existe', 1;

            UPDATE barra SET nombre = @nombre, tipo = @tipo WHERE id = @barra_id;
            SET @id_resultante = @barra_id;
        END

        COMMIT;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK;
        THROW;
    END CATCH
END
GO

-- 5.10 Cortar una barra o volver a abrirla
-- Una barra no se borra nunca: tiene ventas colgando y esas ventas son
-- plata que paso. Se corta, que es lo que pasa a las cuatro de la manana
-- cuando una barra queda sin gente.
CREATE OR ALTER PROCEDURE usp_cambiar_estado_barra
    @barra_id INT,
    @activa   BIT
AS
BEGIN
    SET NOCOUNT ON;

    IF NOT EXISTS (SELECT 1 FROM barra WHERE id = @barra_id)
        THROW 50021, 'La barra no existe', 1;

    -- A proposito NO se toca la caja que este abierta. Cortar una barra
    -- quiere decir "no se abren cajas nuevas aca", no "corten lo que esta
    -- pasando": el cajero sigue cobrando y cierra cuando cuenta la plata.
    UPDATE barra SET activa = @activa WHERE id = @barra_id;
END
GO

-- 5.11 Anotar quien puede trabajar en una barra
-- Recibe la lista completa, no de a uno: [2,5,7] deja exactamente esos tres.
-- Con [] la barra queda libre, que es como viene de fabrica y significa que
-- cualquiera puede abrirle caja.
CREATE OR ALTER PROCEDURE usp_asignar_cajeros
    @barra_id      INT,
    @usuarios_json NVARCHAR(MAX)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    BEGIN TRY
        BEGIN TRANSACTION;

        IF NOT EXISTS (SELECT 1 FROM barra WHERE id = @barra_id)
            THROW 50021, 'La barra no existe', 1;

        DECLARE @ids TABLE (usuario_id INT PRIMARY KEY);
        INSERT INTO @ids (usuario_id)
        SELECT DISTINCT CAST(value AS INT)
          FROM OPENJSON(ISNULL(@usuarios_json, N'[]'));

        IF EXISTS (SELECT 1 FROM @ids i
                    WHERE NOT EXISTS (SELECT 1 FROM usuario u
                                       WHERE u.id = i.usuario_id AND u.activo = 1))
            THROW 50023, 'Hay alguien en la lista que no existe o esta dado de baja', 1;

        -- Un admin no se anota: ya abre cualquier barra. Si viene uno en la
        -- lista se lo saca en silencio, para que no quede una fila que no
        -- significa nada y confunda al que lea la tabla manana.
        DELETE FROM @ids
         WHERE usuario_id IN (SELECT id FROM usuario WHERE rol = 'admin');

        -- Se borra y se vuelve a escribir: asi lo que queda guardado es
        -- exactamente lo que muestra la pantalla, sin diferencias raras.
        DELETE FROM usuario_barra WHERE barra_id = @barra_id;

        INSERT INTO usuario_barra (usuario_id, barra_id)
        SELECT usuario_id, @barra_id FROM @ids;

        COMMIT;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK;
        THROW;
    END CATCH
END
GO

CREATE OR ALTER PROCEDURE usp_buscar_ventas
    @fecha_desde  DATE          = NULL,
    @fecha_hasta  DATE          = NULL,
    @barra_id     INT           = NULL,
    @medio_pago   VARCHAR(20)   = NULL,
    @estado       VARCHAR(10)   = NULL,
    @texto        NVARCHAR(100) = NULL
AS
BEGIN
    SET NOCOUNT ON;

    SELECT DISTINCT
        v.id          AS venta_id,
        v.creada_en,
        b.nombre      AS barra,
        u.nombre      AS cajero,
        v.medio_pago,
        v.cuotas,
        v.total,
        v.estado
      FROM venta v
      JOIN caja    c ON c.id = v.caja_id
      JOIN barra   b ON b.id = c.barra_id
      JOIN usuario u ON u.id = c.cajero_id
      LEFT JOIN venta_item vi ON vi.venta_id = v.id
     WHERE (@fecha_desde IS NULL OR CAST(v.creada_en AS DATE) >= @fecha_desde)
       AND (@fecha_hasta IS NULL OR CAST(v.creada_en AS DATE) <= @fecha_hasta)
       AND (@barra_id    IS NULL OR c.barra_id   = @barra_id)
       AND (@medio_pago  IS NULL OR v.medio_pago = @medio_pago)
       AND (@estado      IS NULL OR v.estado     = @estado)
       AND (@texto       IS NULL OR vi.producto_nombre LIKE '%' + @texto + '%')
     ORDER BY v.creada_en DESC;
END
GO


CREATE OR ALTER PROCEDURE usp_cambiar_estado_entrada
    @entrada_id    INT,
    @nuevo_estado  VARCHAR(10)
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    BEGIN TRY
        BEGIN TRANSACTION;

        DECLARE @estado_actual VARCHAR(10);
        SELECT @estado_actual = estado FROM entrada WHERE id = @entrada_id;

        IF @estado_actual IS NULL
            THROW 50016, 'La entrada no existe', 1;

        IF @nuevo_estado NOT IN ('consumida','caducada','anulada')
            THROW 50014, 'Estado destino invalido', 1;

        IF NOT (
            (@estado_actual = 'activa'    AND @nuevo_estado IN ('consumida','caducada','anulada'))
         OR (@estado_actual = 'consumida' AND @nuevo_estado = 'caducada')
        )
            THROW 50014, 'Transicion de estado no permitida', 1;

        UPDATE entrada
           SET estado = @nuevo_estado
         WHERE id = @entrada_id;

        COMMIT;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK;
        THROW;
    END CATCH
END
GO



-- =====================================================================
-- 6. VISTAS
-- Consultas de lectura ya armadas, para no repetir los JOIN
-- en cada procedimiento.
-- =====================================================================

CREATE OR ALTER VIEW v_ventas_detalle AS
SELECT
    v.id          AS venta_id,
    b.nombre      AS barra,
    u.nombre      AS cajero,
    v.creada_en,
    vi.producto_nombre,
    vi.cantidad,
    vi.precio_unitario,
    vi.subtotal,
    v.medio_pago,
    v.cuotas,
    v.total       AS total_venta,
    v.estado,
    e.codigo      AS entrada_codigo
FROM venta v
JOIN caja       c  ON c.id  = v.caja_id
JOIN barra      b  ON b.id  = c.barra_id
JOIN usuario    u  ON u.id  = c.cajero_id
JOIN venta_item vi ON vi.venta_id = v.id
LEFT JOIN entrada e ON e.id = v.entrada_id;
GO

CREATE OR ALTER VIEW v_caja_resumen AS
SELECT
    c.id          AS caja_id,
    c.barra_id,
    b.nombre      AS barra,
    u.nombre      AS cajero,
    c.fecha,
    c.abierta_en,
    c.cerrada_en,
    c.estado,
    c.fondo_inicial,
    c.total_vendido,
    ISNULL(SUM(CASE WHEN v.medio_pago = 'efectivo' AND v.estado = 'pagada' THEN v.total END), 0) AS total_efectivo,
    ISNULL(SUM(CASE WHEN v.medio_pago = 'debito'   AND v.estado = 'pagada' THEN v.total END), 0) AS total_debito,
    ISNULL(SUM(CASE WHEN v.medio_pago = 'credito'  AND v.estado = 'pagada' THEN v.total END), 0) AS total_credito,
    ISNULL(SUM(CASE WHEN v.medio_pago = 'qr'       AND v.estado = 'pagada' THEN v.total END), 0) AS total_qr,
    ISNULL(SUM(CASE WHEN v.medio_pago = 'entrada'  AND v.estado = 'pagada' THEN v.total END), 0) AS total_entrada,
    COUNT(CASE WHEN v.estado = 'pagada' THEN 1 END) AS cant_ventas
FROM caja c
JOIN barra   b ON b.id = c.barra_id
JOIN usuario u ON u.id = c.cajero_id
LEFT JOIN venta v ON v.caja_id = c.id
GROUP BY c.id, c.barra_id, b.nombre, u.nombre, c.fecha, c.abierta_en, c.cerrada_en,
         c.estado, c.fondo_inicial, c.total_vendido;
GO

