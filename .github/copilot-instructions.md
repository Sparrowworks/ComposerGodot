# Repository Instructions

## Project Summary

ComposerGodot is a Godot 4 GDScript addon and a small demo project. The editor plugin registers `addons/composer_godot/Composer.gd` as the global `Composer` autoload. The addon is the product code; `Startup`, `Menu`, `Game`, and the loading-screen folders demonstrate integration.

## Build and Run

- Open or run the project with Godot 4.7:
  - Editor: `godot --editor --path .`
  - Running project: `godot --path .`
  - Headless import/check: `godot --headless --path . --editor --quit`
- There is no compiled build step or package manifest. The distributable is assembled by `.github/workflows/release.yml` from the addon files, `README.md`, and `LICENSE`.
- No automated test suite is currently present. Validate scene loading and signal behavior by running the project in the Godot editor or headless when possible.

## Format and Lint

Formatting and linting use `gdtoolkit` tools:

- Install: `python -m pip install gdtoolkit`
- Format one file: `gdformat path/to/file.gd`
- Format all repository GDScript: `gdformat addons/composer_godot/*.gd Game/*.gd Menu/*.gd Startup/*.gd StartupFade/*.gd "Load Screen"/*.gd LoadScreenFade/*.gd`
- Lint one file: `gdlint path/to/file.gd`
- Lint all repository GDScript: `gdlint addons/composer_godot/*.gd Game/*.gd Menu/*.gd Startup/*.gd StartupFade/*.gd "Load Screen"/*.gd LoadScreenFade/*.gd`

The static-checks workflow is in `.github/workflows/formatter.yml`. It currently references `src/`, which this repository does not have; lint failures are explicitly allowed by `|| true`. Do not infer that an unchanged CI workflow means formatting is enforced for the whole repository.

## Architecture

### Composer addon

`addons/composer_godot/Composer.gd` is a `Node` implementing the scene manager:

- `plugin_composer.gd` adds/removes `Composer.gd` as an autoload while the editor plugin is enabled.
- `load_scene()` starts a threaded resource load and serializes access with `_is_loading`.
- `_check_loading_status()` polls `ResourceLoader` with a `Timer`.
- `finished_loading` receives an instantiated `Node`; Composer attaches transfer metadata before deferring `add_child`. The busy state remains set until the node enters the tree.
- When a replacement enters the tree, Composer updates `SceneTree.current_scene`. The default root replaces the initial scene; a custom root preserves its host nodes while Composer tracks its own loaded scene.
- Loading is driven through the global autoload; the demo waits on `finished_initialising` before calling Composer when startup order may not yet be complete.

The public API and signals are documented in `README.md`:

- `load_scene(path, data)` replaces the active scene and optionally transfers dictionary data.
- `setup_load_screen(path)` and `clear_load_screen()` manage one loading-screen instance.
- `updated_loading(path, progress)`, `finished_loading(scene)`, `invalid_scene(path)`, `failed_loading(path)`, and `loading_activated()` are the integration points.

### Loading-screen contract

Loading screens in the demo connect to `Composer.finished_loading` and `Composer.updated_loading`, store the loaded scene, connect to `Composer.loading_activated`, and remove themselves only after the transition is complete. Destination scenes implement `on_loading_activated()` so the loading screen can emit `loading_activated` after user activation or an animation.

The startup flow is `Startup/Startup.tscn` -> `StartupFade/StartupFade.tscn` -> `Menu/menu.tscn`; menu/game scenes then demonstrate standard and fade loading-screen variants.

### Data transfer

With `unpack_data == true`, each entry in `data_to_transfer` becomes scene metadata using the dictionary key. With `unpack_data == false`, the whole dictionary is stored as metadata under `transferred_data`. Preserve this behavior when changing `_on_finished_loading`.

## Repository Conventions

- Use Godot 4 GDScript syntax and typed GDScript where the surrounding file does so. Public addon variables and signals are intentionally exposed for downstream projects.
- Reference scenes and scripts with `res://` paths in runtime code.
- Keep tree mutation and child attachment deferred where Composer or the loading-screen examples already use `call_deferred` or `root.call_deferred`.
- Keep `_`-prefixed methods and fields private to the implementation. Do not rename public API members in `Composer.gd` or `README.md` without updating both.
- Loading-screen implementations should disconnect per-scene signal connections after activation to avoid stale connections; follow `load_screen.gd`, `fade_load_screen.gd`, and `startup_fade.gd`.
- The plugin manifest is `addons/composer_godot/plugin.cfg`; plugin changes must remain compatible with `_enter_tree()`/`_exit_tree()` autoload registration in `plugin_composer.gd`.
- `.godot/`, `.mono/`, generated imports, and export artifacts are ignored and should not be edited or added by hand. `.gd.uid` files are generated Godot identifiers and belong to the existing scene/script setup.
- Keep release changes limited to files explicitly copied by `.github/workflows/release.yml`; `Composer.zip` must contain `addons/composer_godot/` plus the project documentation/license.
