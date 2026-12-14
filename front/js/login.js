// front/js/login.js
import { login } from "./api.js";
import { guardarSesion, sesionActual } from "./sesion.js";

// Si en esta pestania ya hay alguien identificado, el formulario sobra.
if (sesionActual()) location.replace("index.html");

const $ = (id) => document.getElementById(id);

const formulario = $("formLogin");
const campoUsuario = $("usuario");
const campoContrasena = $("contrasena");
const boton = $("btnEntrar");
const error = $("errorLogin");

function mostrarError(texto) {
  error.textContent = texto;
  error.hidden = false;
}

formulario.addEventListener("submit", async (e) => {
  e.preventDefault(); // sin esto el navegador recarga la pagina y pierde todo
  error.hidden = true;

  const usuario = campoUsuario.value.trim();
  const contrasena = campoContrasena.value;

  if (!usuario || !contrasena) {
    mostrarError("Completá el usuario y la contraseña");
    (usuario ? campoContrasena : campoUsuario).focus();
    return;
  }

  // Mientras la peticion viaja, el boton queda bloqueado: si no, dos clicks
  // seguidos mandan dos logins.
  boton.disabled = true;
  boton.textContent = "Entrando…";

  try {
    const sesion = await login({ usuario, contrasena });
    guardarSesion(sesion);
    // replace y no href: asi el boton Atras del navegador no vuelve al login
    location.replace("index.html");
  } catch (err) {
    // El mensaje es el que armo authService ("Usuario o contraseña
    // incorrectos"), que no aclara cual de los dos esta mal a proposito.
    mostrarError(err.message);

    // El usuario queda escrito: lo unico que se borra es la contrasena, que
    // es lo unico que hay que volver a tipear.
    campoContrasena.value = "";
    campoContrasena.focus();

    boton.disabled = false;
    boton.textContent = "Entrar";
  }
});

// Apenas empieza a corregir, el cartel de error molesta: se va solo.
formulario.addEventListener("input", () => {
  error.hidden = true;
});
