// back/services/password.js
// Convierte una contrasena en un hash y verifica si una contrasena tipeada
// coincide con un hash guardado. Es el unico archivo del proyecto que sabe
// como se guardan las contrasenas.
//
// Usa scrypt, que viene incluido en Node (modulo crypto): no hace falta
// instalar nada. scrypt es lento a proposito, para que probar contrasenas
// una por una sea caro.
//
// Cada usuario lleva su propia "sal" (unos bytes al azar que se mezclan con
// la contrasena). Por eso dos usuarios con la misma contrasena quedan con
// hashes distintos, y una tabla de hashes conocidos no sirve de nada.
const crypto = require("crypto");

const BYTES_DE_SAL = 16;  // 16 bytes = 32 caracteres en hexadecimal
const LARGO_CLAVE = 32;   // 32 bytes = 64 caracteres en hexadecimal

// Devuelve un texto con tres partes separadas por $:
//   scrypt$<sal en hex>$<hash en hex>
// La sal viaja junto al hash porque para verificar hay que volver a usarla.
// No es un secreto: lo secreto es la contrasena.
function hashear(contrasena) {
  const sal = crypto.randomBytes(BYTES_DE_SAL);
  const clave = crypto.scryptSync(String(contrasena), sal, LARGO_CLAVE);
  return `scrypt$${sal.toString("hex")}$${clave.toString("hex")}`;
}

// true si la contrasena tipeada genera el mismo hash que el guardado.
// Nunca se desencripta nada: un hash no se puede dar vuelta. Lo unico que
// se puede hacer es volver a calcularlo y comparar.
function verificar(contrasena, almacenado) {
  const partes = String(almacenado || "").split("$");
  if (partes.length !== 3 || partes[0] !== "scrypt") return false;

  const sal = Buffer.from(partes[1], "hex");
  const esperado = Buffer.from(partes[2], "hex");
  if (sal.length === 0 || esperado.length === 0) return false;

  const calculado = crypto.scryptSync(String(contrasena), sal, esperado.length);

  // timingSafeEqual compara siempre en el mismo tiempo, no corta en la
  // primera letra distinta. Asi nadie puede deducir el hash midiendo
  // cuanto tarda la respuesta.
  return crypto.timingSafeEqual(esperado, calculado);
}

module.exports = { hashear, verificar };
