const mapaCodigos = {
  50001: 400, 50002: 400, 50003: 400, 50004: 400, 50005: 400,
  50006: 403, 50007: 409, 50008: 404, 50009: 409,
  50010: 400, 50011: 404, 50012: 403, 50013: 404,
  50014: 400, 50016: 404,
  // 50020 no viene de un THROW de la base: lo lanza authService cuando el
  // usuario o la contrasena no coinciden. 401 = "no te identificaste bien".
  50020: 401,
  // 50021 lo tiran los procedimientos de barras cuando la barra no existe
  // o esta cortada. 50022: ya hay una barra con ese nombre. 50023: el dato
  // que llego no sirve (nombre vacio, tipo que no es general ni vip).
  50021: 404,
  50022: 409,
  50023: 400
};

function errorHandler(err, req, res, next) {
  const codigo = err.number || null;
  const status = mapaCodigos[codigo] || 500;

  if (status >= 500) console.error("[ERROR 5xx]", err);
  else console.warn(`[ERROR ${status}] ${codigo}: ${err.message}`);

  res.status(status).json({
    error: { codigo, mensaje: err.message || "Error interno" }
  });
}

module.exports = errorHandler;