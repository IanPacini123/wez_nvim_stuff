//! Partes do coletor que nao dependem do sistema operacional.
use std::time::Duration;

/// Sem GUI por este tempo, o coletor encerra.
pub const TOLERANCIA_SEM_GUI: Duration = Duration::from_secs(6);

#[derive(Debug, Clone, Copy)]
pub struct Leitura {
    pub cpu: f32,
    pub ram_usada: u64,
    pub ram_total: u64,
    /// Segundos desde 1970.
    pub em: u64,
}

pub fn para_json(l: &Leitura) -> String {
    format!(
        r#"{{"cpu":{:.1},"ram_usada":{},"ram_total":{},"em":{}}}"#,
        l.cpu, l.ram_usada, l.ram_total, l.em
    )
}

pub fn eh_gui(nome: &str) -> bool {
    nome.strip_suffix(".exe").unwrap_or(nome) == "wezterm-gui"
}

pub fn deve_encerrar(sem_gui: Duration) -> bool {
    sem_gui >= TOLERANCIA_SEM_GUI
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn json_tem_os_campos_que_o_rodape_le() {
        let l = Leitura { cpu: 23.44, ram_usada: 100, ram_total: 200, em: 1_800_000_000 };
        assert_eq!(para_json(&l), r#"{"cpu":23.4,"ram_usada":100,"ram_total":200,"em":1800000000}"#);
    }

    #[test]
    fn reconhece_a_gui_e_ignora_o_mux() {
        assert!(eh_gui("wezterm-gui.exe"));
        assert!(eh_gui("wezterm-gui"));
        assert!(!eh_gui("wezterm-mux-server.exe"));
        assert!(!eh_gui("wezterm-metricas.exe"));
    }

    #[test]
    fn encerra_so_depois_da_tolerancia() {
        assert!(!deve_encerrar(Duration::from_secs(2)));
        assert!(deve_encerrar(TOLERANCIA_SEM_GUI));
    }
}
