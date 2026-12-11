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

/// Servidor de cuentas / consola de TecnoAsist (rustdesk-api tras nginx en el VPS).
pub const API_SERVER: &str = "https://asist.tecnopccs.com";

/// true si el "Servidor ID" escrito a mano es el de TecnoAsist (con o sin puerto).
pub fn es_servidor_propio(custom: &str) -> bool {
    let host = custom.trim().split(':').next().unwrap_or("").trim_end_matches('.');
    host.eq_ignore_ascii_case("asist.tecnopccs.com")
}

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
    // Una sola vez por equipo (tambien en los ya instalados): el tecnico puede
    // cambiar la configuracion de TecnoAsist del cliente desde la sesion.
    // La marca evita volver a activarlo si alguien lo apaga despues.
    const OPT_REMOTE_CFG_DONE: &str = "tecnoasist-remote-config-set";
    if Config::get_option(OPT_REMOTE_CFG_DONE).is_empty() {
        Config::set_option("allow-remote-config-modification".to_owned(), "Y".to_owned());
        Config::set_option(OPT_REMOTE_CFG_DONE.to_owned(), "Y".to_owned());
    }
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

// ---------------------------------------------------------------------------
// Aviso de version nueva (reemplaza la consulta a api.rustdesk.com).
//
// Cada compilacion lleva su etiqueta (TECNOASIST_BUILD = "1.5.3-tecnoasist.3"),
// y el workflow de publicacion deja version.json en la raiz de las descargas
// con {"version": "<ultima etiqueta estable>"}. Si es mas nueva, la app muestra el
// aviso "Hay una version nueva" que lleva a la descarga de TecnoPC-CS.

/// Etiqueta de esta compilacion (vacia en compilaciones locales: sin aviso).
pub const BUILD: &str = match option_env!("TECNOASIST_BUILD") {
    Some(v) => v,
    None => "",
};
// Raiz publica de las descargas: ruta privada servida por nginx en el VPS.
const VERSION_URL: &str = concat!("https://descargas.tecnopccs.com/d/f0edc95f13edeab24328f425", "/version.json");
const DOWNLOADS_URL: &str = concat!("https://descargas.tecnopccs.com/d/f0edc95f13edeab24328f425", "/versiones");

/// "1.5.3-tecnoasist.12-test" -> (version base como numero, 12)
fn parse_build(tag: &str) -> Option<(i64, u32)> {
    let (base, rest) = tag.trim().split_once("-tecnoasist.")?;
    let n: String = rest.chars().take_while(|c| c.is_ascii_digit()).collect();
    Some((hbb_common::get_version_number(base), n.parse().ok()?))
}

pub async fn check_update() -> hbb_common::ResultType<()> {
    let Some(mine) = parse_build(BUILD) else {
        crate::common::clear_software_update_url();
        return Ok(());
    };
    let client = crate::hbbs_http::create_http_client_async(
        hbb_common::tls::TlsType::Rustls,
        false,
    );
    let resp: serde_json::Value = client
        .get(VERSION_URL)
        .send()
        .await?
        .error_for_status()?
        .json()
        .await?;
    let latest = resp
        .get("version")
        .and_then(|v| v.as_str())
        .unwrap_or_default()
        .trim()
        .to_owned();
    match parse_build(&latest) {
        Some(l) if l > mine => {
            // La ultima parte de la URL es lo que la app muestra como version nueva.
            let url = format!("{DOWNLOADS_URL}/{latest}");
            log::info!("TecnoAsist: version nueva disponible {latest} (actual {BUILD})");
            #[cfg(feature = "flutter")]
            {
                let mut m = std::collections::HashMap::new();
                m.insert("name", "check_software_update_finish");
                m.insert("url", url.as_str());
                if let Ok(data) = serde_json::to_string(&m) {
                    let _ = crate::flutter::push_global_event(crate::flutter::APP_TYPE_MAIN, data);
                }
            }
            *crate::common::SOFTWARE_UPDATE_URL.lock().unwrap() = url;
        }
        _ => crate::common::clear_software_update_url(),
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::{es_servidor_propio, parse_build};

    #[test]
    fn servidor_propio() {
        assert!(es_servidor_propio("asist.tecnopccs.com"));
        assert!(es_servidor_propio("Asist.TecnoPCCS.com:21116"));
        assert!(!es_servidor_propio("otro.ejemplo.com"));
        assert!(!es_servidor_propio("asist.tecnopccs.com.evil.com"));
    }

    #[test]
    fn compara_etiquetas() {
        assert!(parse_build("1.5.3-tecnoasist.3").unwrap() > parse_build("1.5.3-tecnoasist.2").unwrap());
        assert!(parse_build("1.5.3-tecnoasist.10").unwrap() > parse_build("1.5.3-tecnoasist.9-test").unwrap());
        assert!(parse_build("1.5.4-tecnoasist.0").unwrap() > parse_build("1.5.3-tecnoasist.12").unwrap());
        assert!(parse_build("1.5.3").is_none());
        assert!(parse_build("").is_none());
    }
}

// ---------------------------------------------------------------------------
// Registro de sesiones del tecnico (para llevar control y facturar).
//
// Cada conexion SALIENTE (control, archivos, terminal...) se anota al cerrarse en
// "tecnoasist-sesiones.csv", en la carpeta de configuracion del usuario. Separador ';'
// y BOM UTF-8 para que Excel en espanol lo abra directo en columnas.

const SESSION_LOG_FILE: &str = "tecnoasist-sesiones.csv";

lazy_static::lazy_static! {
    /// (id, tipo) -> (inicio, nombre del equipo)
    static ref OPEN_SESSIONS: std::sync::Mutex<
        std::collections::HashMap<(String, String), (chrono::DateTime<chrono::Local>, String)>,
    > = Default::default();
}

pub fn session_log_path() -> std::path::PathBuf {
    Config::path(SESSION_LOG_FILE)
}

/// Llamar cuando la sesion queda establecida (el equipo remoto envio su informacion).
pub fn session_started(id: &str, kind: &str, hostname: &str) {
    let alias = hbb_common::config::PeerConfig::load(id)
        .options
        .get("alias")
        .cloned()
        .unwrap_or_default();
    let name = if alias.is_empty() {
        hostname.to_owned()
    } else if hostname.is_empty() || alias == hostname {
        alias
    } else {
        format!("{alias} ({hostname})")
    };
    OPEN_SESSIONS
        .lock()
        .unwrap()
        .entry((id.to_owned(), kind.to_owned()))
        .or_insert((chrono::Local::now(), name));
}

/// Llamar al cerrarse la conexion. Si nunca llego a establecerse, no anota nada.
pub fn session_ended(id: &str, kind: &str) {
    let Some((start, name)) = OPEN_SESSIONS
        .lock()
        .unwrap()
        .remove(&(id.to_owned(), kind.to_owned()))
    else {
        return;
    };
    let end = chrono::Local::now();
    let minutes = ((end - start).num_seconds().max(0) as f64 / 60.0 * 10.0).round() / 10.0;
    let clean = |s: &str| s.replace([';', '\n', '\r', '"'], " ");
    let line = format!(
        "{};{};{};{};{};{};{}\r\n",
        start.format("%Y-%m-%d"),
        start.format("%H:%M"),
        end.format("%H:%M"),
        format!("{minutes:.1}").replace('.', ","),
        clean(id),
        clean(&name),
        kind
    );
    if let Err(e) = append_session_line(&line) {
        log::error!("TecnoAsist: no se pudo escribir el registro de sesiones: {e}");
    }
}

fn append_session_line(line: &str) -> std::io::Result<()> {
    use std::io::Write;
    let path = session_log_path();
    if let Some(dir) = path.parent() {
        std::fs::create_dir_all(dir)?;
    }
    let new_file = !path.exists();
    let mut f = std::fs::OpenOptions::new()
        .create(true)
        .append(true)
        .open(&path)?;
    if new_file {
        f.write_all("\u{feff}Fecha;Inicio;Fin;Minutos;ID;Equipo;Tipo\r\n".as_bytes())?;
    }
    f.write_all(line.as_bytes())
}
