// back/controllers/authController.js
// Capa HTTP del login: traduce la peticion web en una llamada al service y
// devuelve la respuesta en JSON. No sabe nada de SQL ni de hashes.
// No lleva try/catch: si algo falla, el asyncHandler manda el error al
// middleware errorHandler, que lo traduce al codigo HTTP que corresponde.
const authService = require("../services/authService");

// POST /api/login
// Espera { "usuario": "boliche", "contrasena": "1234" }
// Devuelve { id, nombre, usuario, barra, rol } y nunca la contrasena.
async function postLogin(req, res) {
  const { usuario, contrasena } = req.body || {};

  if (!usuario || !contrasena) {
    return res.status(400).json({
      error: { codigo: null, mensaje: "Faltan el usuario y la contraseña" },
    });
  }

  const sesion = await authService.login(String(usuario).trim(), String(contrasena));
  res.json(sesion);
}

module.exports = { postLogin };
