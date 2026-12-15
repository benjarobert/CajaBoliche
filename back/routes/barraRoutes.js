// back/routes/barraRoutes.js
// Rutas de las barras. El prefijo /api lo agrega app.js al montarlas.
const express = require("express");
const router = express.Router();
const asyncHandler = require("../middlewares/asyncHandler");
const controller = require("../controllers/barraController");

router.get("/barras", asyncHandler(controller.getBarras));
router.post("/barras", asyncHandler(controller.postBarra));
router.put("/barras/:id", asyncHandler(controller.putBarra));
router.put("/barras/:id/estado", asyncHandler(controller.putEstado));
router.put("/barras/:id/cajeros", asyncHandler(controller.putCajeros));

module.exports = router;
