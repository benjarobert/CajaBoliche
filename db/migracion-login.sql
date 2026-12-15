-- =====================================================================
-- db/migracion-login.sql
-- Agrega el login a una base que YA ESTA CREADA, sin borrar nada.
--
-- script.sql arranca con DROP TABLE: si lo corres de nuevo perdes las
-- ventas, las cajas y las entradas que ya tenes cargadas. Este archivo
-- hace lo mismo pero a lo ya existente: agrega la columna usuario y
-- reemplaza los PIN en texto plano por hashes de verdad.
--
--   sqlcmd -S localhost -E -i "db/migracion-login.sql"
--
-- Se puede correr mas de una vez sin romper nada.
-- =====================================================================
USE [Boliche.RobertBertinoSuarez];
GO

-- 1) La columna nueva. Entra como NULL porque las filas que ya existen
--    todavia no tienen valor; al final se la pone en NOT NULL.
IF COL_LENGTH('usuario', 'usuario') IS NULL
BEGIN
    ALTER TABLE usuario ADD usuario VARCHAR(50) NULL;
    PRINT 'Columna usuario.usuario agregada';
END
ELSE
    PRINT 'La columna usuario.usuario ya existia';
GO

-- 2) Los tres logins. Las contrasenas no estan aca: lo que se guarda es el
--    hash scrypt (ver back/services/password.js).
--
--      usuario     contrasena   rol      barra
--      boliche     1234         admin    ambas
--      cajero      1234         cajero   general
--      cajerovip   5678         cajero   vip
--
UPDATE usuario
   SET usuario  = 'boliche',
       pin_hash = 'scrypt$def5a2d21b310de4dd98867290b5f617$3afcd8f5d10141dbd0f990f976ffbfdf80665aa45e6fa9359bfb4db0044474bd'
 WHERE nombre = N'Admin';

UPDATE usuario
   SET usuario  = 'cajero',
       pin_hash = 'scrypt$b1e085b5d8ab5a90f79fed1bf55118d4$e32b67c41a3ca4529f129ed6d27bee27a56d070d0565ea66ea88dc763381f5b8'
 WHERE nombre = N'Juan';

UPDATE usuario
   SET usuario  = 'cajerovip',
       pin_hash = 'scrypt$8cbcd4e27c17468891d698e531242247$e496c420402c448b14901da8772bc5fbbf0b5052415023f86ec1fbf851611eba'
 WHERE nombre = N'Micaela';
GO

-- 3) Si quedo algun usuario viejo sin login, se le arma uno con el nombre
--    para que la columna pueda pasar a NOT NULL. Ese usuario no va a poder
--    entrar hasta que se le cargue una contrasena hasheada.
UPDATE usuario
   SET usuario = LOWER(LEFT(CAST(nombre AS VARCHAR(50)), 50))
 WHERE usuario IS NULL;
GO

-- 4) Ahora si, obligatoria.
IF EXISTS (
    SELECT 1 FROM sys.columns
     WHERE object_id = OBJECT_ID('usuario')
       AND name = 'usuario'
       AND is_nullable = 1
)
BEGIN
    ALTER TABLE usuario ALTER COLUMN usuario VARCHAR(50) NOT NULL;
    PRINT 'usuario.usuario ahora es NOT NULL';
END
GO

-- 5) Que no se repita el nombre de usuario. Esto lo hace cumplir la base,
--    no el codigo: el alta de un usuario repetido se rechaza en el momento
--    en que se hace, no tres meses despues cuando los numeros no cierran.
IF NOT EXISTS (
    SELECT 1 FROM sys.key_constraints
     WHERE parent_object_id = OBJECT_ID('usuario')
       AND name = 'uq_usuario_login'
)
BEGIN
    ALTER TABLE usuario ADD CONSTRAINT uq_usuario_login UNIQUE (usuario);
    PRINT 'Restriccion uq_usuario_login agregada';
END
ELSE
    PRINT 'La restriccion uq_usuario_login ya existia';
GO

-- 6) Como quedo
SELECT id, nombre, usuario, barra, rol, activo,
       LEFT(pin_hash, 7) AS algoritmo
  FROM usuario
 ORDER BY id;
GO
