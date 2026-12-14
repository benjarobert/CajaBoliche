// front/js/sesion.js
// Quien esta usando el sistema en esta pestania. Lo usan las cuatro paginas:
// login.html para guardar la sesion y las otras tres para exigirla.

// sessionStorage, no localStorage: la sesion dura lo que dura la pestania.
// Si el encargado cierra el navegador al final de la noche, la proxima
// persona que lo abra tiene que volver a identificarse.
const CLAVE = "cajaboliche.sesion";

export function guardarSesion(sesion) {
  sessionStorage.setItem(CLAVE, JSON.stringify(sesion));
}

// Devuelve { id, nombre, usuario, barra, rol } o null si no hay nadie.
export function sesionActual() {
  try {
    return JSON.parse(sessionStorage.getItem(CLAVE));
  } catch {
    return null; // si quedo basura guardada, es lo mismo que no haber nadie
  }
}

export function cerrarSesion() {
  sessionStorage.removeItem(CLAVE);
  location.replace("login.html");
}

// Se llama arriba de todo en cada pagina protegida.
// Si no hay sesion manda al login y corta la ejecucion del archivo con un
// throw: sin el, el resto de la pagina seguiria corriendo sin datos y
// tiraria errores mientras el navegador todavia no cambio de direccion.
//
// rolesPermitidos: por ejemplo ["admin"] para una pantalla de solo admin.
// Sin el parametro, alcanza con estar identificado.
export function exigirSesion(rolesPermitidos = null) {
  const sesion = sesionActual();

  if (!sesion) {
    location.replace("login.html");
    throw new Error("Sin sesion");
  }

  if (rolesPermitidos && !rolesPermitidos.includes(sesion.rol)) {
    location.replace("index.html");
    throw new Error("Rol sin permiso para esta pantalla");
  }

  return sesion;
}

// El boton Salir lo pinta el componente navbar en las tres paginas. En vez
// de repetir el oyente en cada una, se escucha una sola vez en el document y
// se pregunta si el click cayo adentro del boton (delegacion de eventos).
document.addEventListener("click", (e) => {
  if (e.target.closest("#btnSalir")) cerrarSesion();
});
