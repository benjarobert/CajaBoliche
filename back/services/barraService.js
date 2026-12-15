// back/services/barraService.js
// Capa de acceso a datos de las barras del local y de quien puede trabajar
// en cada una.
//
// Antes esto no existia: 'general' y 'vip' estaban escritas a mano en las
// tablas, en los procedimientos y en los <option> del HTML. Ahora las barras
// son filas, cada local carga las suyas, y este archivo es el unico lugar
// del back que las lee y las escribe.
const { sql, getPool } = require("../config/db");

// -> usp_listar_barras
// Con soloActivas = true (lo normal) devuelve un array, que es lo que
// necesitan los selectores de cobro y del tablero.
// Con false devuelve { barras, usuarios } para la pantalla de barras: ahi
// hacen falta tambien las cortadas y quien esta anotado en cada una.
async function listarBarras(soloActivas = true) {
  const pool = await getPool();
  const peticion = pool.request();
  peticion.input("solo_activas", sql.Bit, soloActivas ? 1 : 0);

  const resultado = await peticion.execute("usp_listar_barras");

  if (soloActivas) return resultado.recordsets[0];

  // El segundo recordset trae una fila por cada par usuario-barra, y los
  // usuarios sin barra con barra_id en NULL. Se agrupa aca para que el front
  // reciba una persona por elemento con su lista de barras.
  const porUsuario = new Map();
  for (const fila of resultado.recordsets[1] || []) {
    if (!porUsuario.has(fila.usuario_id)) {
      porUsuario.set(fila.usuario_id, {
        id: fila.usuario_id,
        nombre: fila.nombre,
        usuario: fila.usuario,
        rol: fila.rol,
        barras: [],
      });
    }
    if (fila.barra_id !== null) porUsuario.get(fila.usuario_id).barras.push(fila.barra_id);
  }

  return { barras: resultado.recordsets[0], usuarios: [...porUsuario.values()] };
}

// -> usp_guardar_barra
// Sin id es un alta; con id edita la que ya existe. El id de la barra nueva
// vuelve por un parametro OUTPUT, igual que en usp_abrir_caja.
async function guardarBarra({ id = null, nombre, tipo }) {
  const pool = await getPool();
  const peticion = pool.request();
  peticion.input("barra_id", sql.Int, id === null ? null : Number(id));
  peticion.input("nombre", sql.NVarChar(50), nombre);
  peticion.input("tipo", sql.VarChar(10), tipo);
  peticion.output("id_resultante", sql.Int);

  const resultado = await peticion.execute("usp_guardar_barra");
  return { id: resultado.output.id_resultante, nombre, tipo };
}

// -> usp_cambiar_estado_barra
// Cortar una barra (activa = false) NO cierra la caja que tenga abierta:
// esa regla vive en el procedimiento y esta explicada ahi.
async function cambiarEstado(id, activa) {
  const pool = await getPool();
  const peticion = pool.request();
  peticion.input("barra_id", sql.Int, Number(id));
  peticion.input("activa", sql.Bit, activa ? 1 : 0);

  await peticion.execute("usp_cambiar_estado_barra");
  return { id: Number(id), activa: Boolean(activa) };
}

// -> usp_asignar_cajeros
// Recibe la lista COMPLETA de quienes pueden trabajar en la barra. Con una
// lista vacia la barra queda libre: cualquiera puede abrirle caja.
async function asignarCajeros(barraId, usuarioIds = []) {
  const pool = await getPool();
  const peticion = pool.request();
  peticion.input("barra_id", sql.Int, Number(barraId));
  peticion.input(
    "usuarios_json",
    sql.NVarChar(sql.MAX),
    JSON.stringify(usuarioIds.map(Number))
  );

  await peticion.execute("usp_asignar_cajeros");
  return { barraId: Number(barraId), usuarios: usuarioIds.map(Number) };
}

module.exports = { listarBarras, guardarBarra, cambiarEstado, asignarCajeros };
