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
    `SELECT u.id, u.nombre, u.usuario, u.pin_hash, u.rol
       FROM usuario u
      WHERE u.usuario = @usuario AND u.activo = 1`
  );

  // Como mucho una fila: usuario lleva UNIQUE en la tabla, asi que es la
  // base la que garantiza que no haya dos personas con el mismo login.
  const fila = resultado.recordset[0];

  // El mensaje es el mismo si el usuario no existe o si la contrasena esta
  // mal, a proposito: si fueran distintos, probando nombres se podria
  // averiguar quien tiene cuenta.
  if (!fila || !verificar(contrasena, fila.pin_hash)) {
    throw noAutorizado("Usuario o contraseña incorrectos");
  }

  // En que barras esta anotado. Esto no es la lista de las que puede abrir:
  // una barra sin nadie anotado la abre cualquiera, asi que ademas de estas
  // puede abrir todas las que esten libres (ver usp_abrir_caja).
  const barras = await pool
    .request()
    .input("id", sql.Int, fila.id)
    .query(
      `SELECT b.id, b.nombre
         FROM usuario_barra ub
         JOIN barra b ON b.id = ub.barra_id
        WHERE ub.usuario_id = @id
        ORDER BY b.nombre`
    );

  return {
    id: fila.id,
    nombre: fila.nombre,
    usuario: fila.usuario,
    rol: fila.rol,
    barras: barras.recordset,
    // Texto listo para mostrar en la barra de navegacion.
    barra: barras.recordset.length
      ? `anotado en ${barras.recordset.map((b) => b.nombre).join(", ")}`
      : "sin barra fija",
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
