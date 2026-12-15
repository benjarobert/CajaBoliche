-- =====================================================================
-- db/migracion-barras.sql
-- Convierte una base que YA EXISTE al esquema de barras, sin perder datos.
--
-- Que cambia:
--   * 'general' y 'vip' eran dos palabras escritas a mano en cuatro tablas.
--     Ahora las barras son filas de la tabla barra y cada local carga las suyas.
--   * Quien puede trabajar en cada barra pasa a la tabla usuario_barra, donde
--     una persona puede figurar en varias. Sin ninguna fila puede trabajar
--     en todas: anotar a alguien le ACHICA el permiso, no se lo da.
--   * Una barra puede tener varias cajas por noche, una abierta a la vez.
--     Eso es el cambio de turno, que el viejo UNIQUE (barra, fecha) no dejaba.
--
--   sqlcmd -S localhost -E -I -i "db/migracion-barras.sql"
--
-- El -I hace falta: la tabla caja pasa a tener un indice filtrado, y SQL
-- Server exige QUOTED_IDENTIFIER ON para escribir en una tabla que tiene uno.
--
-- Se puede correr mas de una vez, y sirve tanto desde el esquema original
-- como desde una base que ya corrio una version anterior de este archivo.
-- Para una instalacion nueva no se usa este archivo sino db/script.sql.
-- =====================================================================
USE [Boliche.RobertBertinoSuarez];
GO
SET QUOTED_IDENTIFIER ON;
GO

-- ---------------------------------------------------------------------
-- 1) Las tablas nuevas
-- ---------------------------------------------------------------------
IF OBJECT_ID('barra') IS NULL
BEGIN
    CREATE TABLE barra (
        id      INT            IDENTITY(1,1) PRIMARY KEY,
        nombre  NVARCHAR(50)   NOT NULL,
        tipo    VARCHAR(10)    NOT NULL,
        activa  BIT            NOT NULL DEFAULT 1,
        CONSTRAINT uq_barra_nombre UNIQUE (nombre),
        CONSTRAINT chk_barra_tipo  CHECK (tipo IN ('general','vip'))
    );
    PRINT '1) Tabla barra creada';
END
ELSE PRINT '1) La tabla barra ya existia';
GO

IF NOT EXISTS (SELECT 1 FROM barra WHERE nombre = N'General')
    INSERT INTO barra (nombre, tipo) VALUES (N'General', 'general');
IF NOT EXISTS (SELECT 1 FROM barra WHERE nombre = N'VIP')
    INSERT INTO barra (nombre, tipo) VALUES (N'VIP', 'vip');
GO

IF OBJECT_ID('usuario_barra') IS NULL
BEGIN
    CREATE TABLE usuario_barra (
        usuario_id INT NOT NULL,
        barra_id   INT NOT NULL,
        CONSTRAINT pk_usuario_barra PRIMARY KEY (usuario_id, barra_id),
        CONSTRAINT fk_ub_usuario FOREIGN KEY (usuario_id) REFERENCES usuario(id) ON DELETE CASCADE,
        CONSTRAINT fk_ub_barra   FOREIGN KEY (barra_id)   REFERENCES barra(id)   ON DELETE CASCADE
    );
    PRINT '   Tabla usuario_barra creada';
END
GO

-- ---------------------------------------------------------------------
-- 2) La columna barra_id en producto y caja
-- ---------------------------------------------------------------------
IF COL_LENGTH('producto','barra_id') IS NULL ALTER TABLE producto ADD barra_id INT NULL;
GO
IF COL_LENGTH('caja','barra_id')     IS NULL ALTER TABLE caja     ADD barra_id INT NULL;
GO

-- ---------------------------------------------------------------------
-- 3) Traducir la palabra al id.
--    Todo va por sp_executesql porque las columnas viejas se borran mas
--    abajo: escritas derecho, en la segunda corrida el lote no compilaria.
-- ---------------------------------------------------------------------
DECLARE @general INT = (SELECT id FROM barra WHERE nombre = N'General');
DECLARE @vip     INT = (SELECT id FROM barra WHERE nombre = N'VIP');

-- producto: un producto en 'ambas' compartia un solo stock entre las dos
-- barras. Ahora cada barra tiene el suyo, asi que no hay traduccion exacta:
-- se lo deja en General y se avisa, para revisarlo a mano.
IF COL_LENGTH('producto','barra') IS NOT NULL
BEGIN
    DECLARE @ambas INT;
    EXEC sp_executesql N'SELECT @n = COUNT(*) FROM producto WHERE barra = ''ambas''',
         N'@n INT OUTPUT', @n = @ambas OUTPUT;
    IF @ambas > 0
        PRINT CONCAT('   OJO: ', @ambas, ' producto(s) estaban en ''ambas''. Quedan en General; revisalos.');

    EXEC sp_executesql N'UPDATE producto SET barra_id = CASE barra WHEN ''vip'' THEN @v ELSE @g END',
         N'@g INT, @v INT', @g = @general, @v = @vip;
END

IF COL_LENGTH('caja','barra') IS NOT NULL
    EXEC sp_executesql N'UPDATE caja SET barra_id = CASE barra WHEN ''vip'' THEN @v ELSE @g END',
         N'@g INT, @v INT', @g = @general, @v = @vip;

-- usuario: se anota en usuario_barra a quien tenia UNA barra asignada, para
-- no ampliarle el permiso a nadie sin avisar. Quien tenia 'ambas' (o NULL)
-- no se anota en ninguna, que es justamente "puede trabajar en todas".
-- Despues se afloja o se aprieta desde la pantalla de barras.
IF COL_LENGTH('usuario','barra') IS NOT NULL
    EXEC sp_executesql N'
        INSERT INTO usuario_barra (usuario_id, barra_id)
        SELECT u.id, CASE u.barra WHEN ''vip'' THEN @v ELSE @g END
          FROM usuario u
         WHERE u.barra IN (''general'',''vip'')
           AND NOT EXISTS (SELECT 1 FROM usuario_barra ub WHERE ub.usuario_id = u.id)',
        N'@g INT, @v INT', @g = @general, @v = @vip;

-- Y si esta base ya corrio una version anterior de este archivo, lo mismo
-- pero desde la columna usuario.barra_id que aquella habia creado.
IF COL_LENGTH('usuario','barra_id') IS NOT NULL
    EXEC sp_executesql N'
        INSERT INTO usuario_barra (usuario_id, barra_id)
        SELECT u.id, u.barra_id
          FROM usuario u
         WHERE u.barra_id IS NOT NULL
           AND NOT EXISTS (SELECT 1 FROM usuario_barra ub WHERE ub.usuario_id = u.id)';

PRINT '3) Palabras traducidas a id, y permisos pasados a usuario_barra';
GO

-- ---------------------------------------------------------------------
-- 4) Sacar lo viejo: primero lo que depende de las columnas, despues ellas
-- ---------------------------------------------------------------------
IF OBJECT_ID('chk_usuario_barra','C')  IS NOT NULL ALTER TABLE usuario  DROP CONSTRAINT chk_usuario_barra;
IF OBJECT_ID('chk_producto_barra','C') IS NOT NULL ALTER TABLE producto DROP CONSTRAINT chk_producto_barra;
IF OBJECT_ID('chk_caja_barra','C')     IS NOT NULL ALTER TABLE caja     DROP CONSTRAINT chk_caja_barra;
IF OBJECT_ID('fk_usuario_barra','F')   IS NOT NULL ALTER TABLE usuario  DROP CONSTRAINT fk_usuario_barra;
IF OBJECT_ID('uq_producto','UQ')       IS NOT NULL ALTER TABLE producto DROP CONSTRAINT uq_producto;

-- uq_caja era UNIQUE (barra, fecha): una sola caja por barra por noche, lo
-- que ademas impedia el cambio de turno. Lo reemplaza el indice de mas abajo.
IF OBJECT_ID('uq_caja','UQ')           IS NOT NULL ALTER TABLE caja     DROP CONSTRAINT uq_caja;

IF EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'idx_producto_barra' AND object_id = OBJECT_ID('producto'))
    DROP INDEX idx_producto_barra ON producto;
GO

-- Las vistas miran las columnas viejas. Se apagan antes de borrarlas; la
-- seccion 7 las vuelve a crear ya corregidas.
IF OBJECT_ID('v_ventas_detalle','V') IS NOT NULL DROP VIEW v_ventas_detalle;
IF OBJECT_ID('v_caja_resumen','V')   IS NOT NULL DROP VIEW v_caja_resumen;
GO

IF COL_LENGTH('usuario','barra')     IS NOT NULL ALTER TABLE usuario  DROP COLUMN barra;
GO
IF COL_LENGTH('usuario','barra_id')  IS NOT NULL ALTER TABLE usuario  DROP COLUMN barra_id;
GO
IF COL_LENGTH('producto','barra')    IS NOT NULL ALTER TABLE producto DROP COLUMN barra;
GO
IF COL_LENGTH('caja','barra')        IS NOT NULL ALTER TABLE caja     DROP COLUMN barra;
GO
PRINT '4) Columnas y restricciones viejas eliminadas';
GO

-- ---------------------------------------------------------------------
-- 5) Obligatorias, con clave foranea, y los indices nuevos
-- ---------------------------------------------------------------------
IF EXISTS (SELECT 1 FROM sys.columns WHERE object_id = OBJECT_ID('producto') AND name = 'barra_id' AND is_nullable = 1)
    ALTER TABLE producto ALTER COLUMN barra_id INT NOT NULL;
GO
IF EXISTS (SELECT 1 FROM sys.columns WHERE object_id = OBJECT_ID('caja') AND name = 'barra_id' AND is_nullable = 1)
    ALTER TABLE caja ALTER COLUMN barra_id INT NOT NULL;
GO

IF OBJECT_ID('fk_producto_barra','F') IS NULL ALTER TABLE producto ADD CONSTRAINT fk_producto_barra FOREIGN KEY (barra_id) REFERENCES barra(id);
IF OBJECT_ID('fk_caja_barra','F')     IS NULL ALTER TABLE caja     ADD CONSTRAINT fk_caja_barra     FOREIGN KEY (barra_id) REFERENCES barra(id);
IF OBJECT_ID('uq_producto','UQ')      IS NULL ALTER TABLE producto ADD CONSTRAINT uq_producto UNIQUE (nombre, sabor, tamanio, barra_id);
GO

IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'idx_producto_barra' AND object_id = OBJECT_ID('producto'))
    CREATE INDEX idx_producto_barra ON producto(barra_id) WHERE activo = 1;

-- Lo unico prohibido ahora es que una barra tenga DOS cajas abiertas a la
-- vez. Cerrada una, se puede abrir otra la misma noche.
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'uq_caja_abierta' AND object_id = OBJECT_ID('caja'))
    CREATE UNIQUE INDEX uq_caja_abierta ON caja(barra_id) WHERE estado = 'abierta';
GO
PRINT '5) Claves foraneas e indices nuevos listos';
GO

-- ---------------------------------------------------------------------
-- 6) Triggers, procedimientos y vistas.
--    Copiados de db/script.sql, que es el archivo que manda. Son todos
--    CREATE OR ALTER: se vuelven a aplicar sin tocar un solo dato.
-- ---------------------------------------------------------------------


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



-- ---------------------------------------------------------------------
-- 7) Como quedo
-- ---------------------------------------------------------------------
SELECT id, nombre, tipo, activa FROM barra ORDER BY id;

SELECT u.nombre AS usuario, u.rol,
       ISNULL(STUFF((SELECT N', ' + b.nombre
                       FROM usuario_barra ub JOIN barra b ON b.id = ub.barra_id
                      WHERE ub.usuario_id = u.id
                      ORDER BY b.nombre
                        FOR XML PATH(''), TYPE).value('.', 'NVARCHAR(MAX)'), 1, 2, ''),
              N'(todas)') AS barras
  FROM usuario u WHERE u.activo = 1 ORDER BY u.id;

SELECT b.nombre AS barra, COUNT(*) AS productos, SUM(p.stock) AS stock_total
  FROM producto p JOIN barra b ON b.id = p.barra_id GROUP BY b.nombre;

SELECT b.nombre AS barra, COUNT(*) AS cajas
  FROM caja c JOIN barra b ON b.id = c.barra_id GROUP BY b.nombre;
GO
