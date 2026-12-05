//! Personalizacion de TecnoAsist (TecnoPC-CS).
//!
//! Primer arranque de cada equipo: genera una contrasena fija y unica por equipo
//! y deja el modo de acceso del tecnico configurado. La contrasena no rota.
use hbb_common::{config::Config, log};
use hbb_common::rand::{rngs::OsRng, Rng};

/// Opcion donde se guarda la contrasena en claro para mostrarla / enviarla al tecnico
/// con el boton "Enviar a mi tecnico". Es el mismo nivel de exposicion que la
/// contrasena temporal de RustDesk, que tambien se muestra en pantalla.
pub const OPT_DEVICE_PASSWORD: &str = "tecnoasist-device-password";

// Sin caracteres ambiguos (0/O/o, 1/l/I) para que sea facil de dictar.
const ALPHABET: &[u8] = b"abcdefghijkmnpqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789";
const LEN: usize = 12;

fn generate_password() -> String {
    let mut rng = OsRng;
    (0..LEN)
        .map(|_| ALPHABET[rng.gen_range(0..ALPHABET.len())] as char)
        .collect()
}

/// Idempotente: solo actua si el equipo aun no tiene contrasena de TecnoAsist.
pub fn first_run_setup() {
    if !Config::get_option(OPT_DEVICE_PASSWORD).is_empty() {
        return;
    }
    let pw = generate_password();
    if !Config::set_permanent_password(&pw) {
        log::error!("TecnoAsist: no se pudo fijar la contrasena del equipo");
        return;
    }
    Config::set_option(OPT_DEVICE_PASSWORD.to_owned(), pw);
    // Acceso del tecnico con la contrasena fija, sin aprobacion manual del cliente.
    Config::set_option("verification-method".to_owned(), "use-permanent-password".to_owned());
    Config::set_option("lang".to_owned(), "es".to_owned());
    Config::set_option("approve-mode".to_owned(), "password".to_owned());
    log::info!("TecnoAsist: contrasena fija del equipo generada");
}
