//! Coletor de CPU e RAM para o rodape do WezTerm.
//! Uso: wezterm-metricas <arquivo.json>
// Sem console: o WezTerm inicia o coletor sem abrir janela.
#![windows_subsystem = "windows"]

use std::fs::{self, File};
use std::path::PathBuf;
use std::thread;
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

use sysinfo::{ProcessRefreshKind, ProcessesToUpdate, System};
use wezterm_metricas::{deve_encerrar, eh_gui, para_json, Leitura};

const INTERVALO: Duration = Duration::from_secs(2);

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let saida = PathBuf::from(std::env::args_os().nth(1).ok_or("falta o arquivo de saida")?);

    // Instancia unica: o sistema solta o lock quando o processo termina, mesmo se for morto.
    let trava = File::create(saida.with_extension("lock"))?;
    if trava.try_lock().is_err() {
        return Ok(());
    }

    let temporario = saida.with_extension("tmp");
    let mut sistema = System::new()?;
    // O uso de CPU e a diferenca entre duas leituras.
    sistema.refresh_cpu_usage();
    let mut gui_vista = Instant::now();

    loop {
        thread::sleep(INTERVALO);

        sistema.refresh_processes_specifics(ProcessesToUpdate::All, true, ProcessRefreshKind::nothing());
        let tem_gui = sistema.processes().values().any(|p| p.name().to_str().is_some_and(eh_gui));
        if tem_gui {
            gui_vista = Instant::now();
        } else if deve_encerrar(gui_vista.elapsed()) {
            return Ok(());
        }

        sistema.refresh_cpu_usage();
        sistema.refresh_memory();
        let leitura = Leitura {
            cpu: sistema.global_cpu_usage(),
            ram_usada: sistema.used_memory(),
            ram_total: sistema.total_memory(),
            em: SystemTime::now().duration_since(UNIX_EPOCH)?.as_secs(),
        };
        // Grava e renomeia, para o rodape nunca ler pela metade. Se o rename falhar
        // porque o arquivo esta aberto, a proxima volta tenta de novo.
        if fs::write(&temporario, para_json(&leitura)).is_ok() {
            let _ = fs::rename(&temporario, &saida);
        }
    }
}
