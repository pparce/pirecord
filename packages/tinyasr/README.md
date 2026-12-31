# tinyasr (Dart)

[TinyASR](https://github.com/dkaraush/tinyasr) (Telegram, Apache 2.0) para Dart/Flutter por FFI.

- `rust/`: copia de `src/`, `include/` y `LICENSE` del commit
  `c2e03f26442ab2e4b9e14c3919a85eede2f86d84`, sin cambios (de `Cargo.toml` solo se quitó `readme`).
  Los modelos no van aquí: los baja la app.
- `hook/build.dart`: la compila con `rustc` al compilar la app. Hace falta
  [rustup](https://rustup.rs); la versión de Rust está en `rust/rust-toolchain.toml`.

Para actualizar: copiar esas carpetas del commit nuevo y pasar las pruebas. Si cambia el formato
de los modelos, cambiar también `lib/voice/tinyasr_engine_io.dart` de la app.
