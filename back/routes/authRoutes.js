// back/routes/authRoutes.js
// Ruta del login. El prefijo /api lo agrega app.js al montarla, asi que lo
// que aca se declara como "/login" termina siendo "/api/login".
const express = require("express");
const router = express.Router();
const asyncHandler = require("../middlewares/asyncHandler");
const controller = require("../controllers/authController");

router.post("/login", asyncHandler(controller.postLogin));

module.exports = router;
