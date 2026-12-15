// back/controllers/barraController.js
// Capa HTTP de las barras: traduce la peticion web en una llamada al service
// y devuelve la respuesta en JSON. No sabe nada de SQL.
// Las validaciones de verdad (nombre repetido, tipo invalido, barra que no
// existe) viven en el procedimiento. Aca solo se mira la forma del dato.
const barraService = require("../services/barraService");

function errorDeEntrada(res, mensaje) {
  return res.status(400).json({ error: { codigo: null, mensaje } });
}

// GET /api/barras            -> [ ... ] solo las activas, para los selectores
// GET /api/barras?todas=1    -> { barras, usuarios } para la pantalla de barras
async function getBarras(req, res) {
  const soloActivas = req.query.todas !== "1";
  res.json(await barraService.listarBarras(soloActivas));
}

// POST /api/barras       Espera { "nombre": "Barra de arriba", "tipo": "general" }
async function postBarra(req, res) {
  const { nombre, tipo } = req.body || {};
  if (!nombre || !tipo) return errorDeEntrada(res, "Faltan el nombre y el tipo de la barra");

  const barra = await barraService.guardarBarra({ nombre, tipo });
  res.status(201).json(barra);
}

// PUT /api/barras/:id    Espera { "nombre": "...", "tipo": "general" }
async function putBarra(req, res) {
  const { nombre, tipo } = req.body || {};
  if (!nombre || !tipo) return errorDeEntrada(res, "Faltan el nombre y el tipo de la barra");

  res.json(await barraService.guardarBarra({ id: req.params.id, nombre, tipo }));
}

// PUT /api/barras/:id/estado    Espera { "activa": false }  -> cortar la barra
async function putEstado(req, res) {
  const { activa } = req.body || {};
  if (typeof activa !== "boolean") return errorDeEntrada(res, "Falta decir si la barra queda activa");

  res.json(await barraService.cambiarEstado(req.params.id, activa));
}

// PUT /api/barras/:id/cajeros   Espera { "usuarios": [2, 5] }
// Con una lista vacia la barra queda libre para cualquiera.
async function putCajeros(req, res) {
  const { usuarios } = req.body || {};
  if (!Array.isArray(usuarios)) return errorDeEntrada(res, "Se esperaba una lista de usuarios");
  if (usuarios.some((id) => !Number.isInteger(Number(id)))) {
    return errorDeEntrada(res, "La lista de usuarios tiene un valor que no es un id");
  }

  res.json(await barraService.asignarCajeros(req.params.id, usuarios));
}

module.exports = { getBarras, postBarra, putBarra, putEstado, putCajeros };
