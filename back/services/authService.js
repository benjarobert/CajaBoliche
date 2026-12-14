// back/services/authService.js
// Capa de acceso a datos del login. Es el unico archivo de este flujo que
// habla SQL: ni el controller ni el front saben que del otro lado hay un
// SQL Server.
//
// A diferencia del resto del proyecto, aca no hay procedimiento almacenado.
// El motivo: la contrasena se verifica con scrypt, que corre en Node. Si la
// comparacion viviera en la base habria que mandarle la contrasena tipeada,
// y entonces viajaria en texto plano hasta el motor.
const { sql, getPool } = require("../config/db");
const { verificar } = require("./password");

// Error con la misma forma que los THROW de los procedimientos, asi el
// middleware errorHandler lo traduce igual que a los demas.
function noAutorizado(mensaje) {
  const error = new Error(mensaje);
  error.number = 50020; // errorHandler lo mapea a 401
  return error;
}

// Busca el usuario y verifica la contrasena.
// Devuelve los datos de la sesion, nunca el hash.
async function login(usuario, contrasena) {
  const pool = await getPool();
  const peticion = pool.request();
  peticion.input("usuario", sql.VarChar(50), usuario);

  const resultado = await peticion.query(
    `SELECT id, nombre, usuario, pin_hash, barra, rol
       FROM usuario
      WHERE usuario = @usuario AND activo = 1
      ORDER BY id`
  );

  // Hoy los tres nombres de usuario son distintos, pero la columna no tiene
  // UNIQUE: la consulta puede traer mas de una fila. En vez de agarrar la
  // primera, se prueba la contrasena contra todas y gana la que verifica.
  // Asi, si manana se repite un nombre de usuario, el login no se rompe.
  const fila = resultado.recordset.find((u) => verificar(contrasena, u.pin_hash));

  // El mensaje es el mismo si el usuario no existe o si la contrasena esta
  // mal, a proposito: si fueran distintos, probando nombres se podria
  // averiguar quien tiene cuenta.
  if (!fila) throw noAutorizado("Usuario o contraseña incorrectos");

  return {
    id: fila.id,
    nombre: fila.nombre,
    usuario: fila.usuario,
    barra: fila.barra,
    rol: fila.rol,
  };
}

// Verifica la contrasena de un usuario ya conocido y devuelve el hash
// guardado.
//
// Para que sirve: usp_anular_venta compara pin_hash = @pin_hash adentro de
// SQL. Ahora lo guardado es un hash con sal, asi que el front no puede
// mandar nada que coincida. La solucion es verificar la contrasena aca y
// pasarle al procedimiento el hash guardado, que si coincide. El control
// del procedimiento (que sea admin y que este activo) queda intacto.
async function verificarContrasena(usuarioId, contrasena) {
  const pool = await getPool();
  const peticion = pool.request();
  peticion.input("id", sql.Int, Number(usuarioId));

  const resultado = await peticion.query(
    "SELECT pin_hash FROM usuario WHERE id = @id AND activo = 1"
  );

  const fila = resultado.recordset[0];
  if (!fila || !verificar(contrasena, fila.pin_hash)) {
    throw noAutorizado("Usuario o contraseña incorrectos");
  }

  return fila.pin_hash;
}

module.exports = { login, verificarContrasena };
