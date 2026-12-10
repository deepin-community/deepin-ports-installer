# Build the Rust `bridge` cdylib and `sidecar` helper from the repository Cargo
# workspace and expose their output paths for bundle installation.
# Set `SKIP_RUST_BUILD=1` to reuse prebuilt artifacts in `target/{debug,release}`.

get_filename_component(RUST_WORKSPACE_DIR "${CMAKE_CURRENT_SOURCE_DIR}/../.." ABSOLUTE)

if(DEFINED ENV{CARGO_TARGET_DIR} AND NOT "$ENV{CARGO_TARGET_DIR}" STREQUAL "")
  set(RUST_TARGET_DIR "$ENV{CARGO_TARGET_DIR}")
else()
  set(RUST_TARGET_DIR "${RUST_WORKSPACE_DIR}/target")
endif()

set(RUST_BUILD_PROFILE "$<IF:$<CONFIG:Debug>,debug,release>")

if(NOT "$ENV{SKIP_RUST_BUILD}" STREQUAL "1")
  find_program(CARGO_EXECUTABLE cargo
    HINTS "$ENV{CARGO_HOME}/bin" "$ENV{USERPROFILE}/.cargo/bin"
    REQUIRED
  )

  add_custom_target(rust_bridge_build ALL
    COMMAND "${CARGO_EXECUTABLE}" build
      --manifest-path "${RUST_WORKSPACE_DIR}/Cargo.toml"
      -p bridge
      -p sidecar
      $<$<NOT:$<CONFIG:Debug>>:--release>
    WORKING_DIRECTORY "${RUST_WORKSPACE_DIR}"
    COMMENT "Building Rust bridge and sidecar crates ($<CONFIG>)"
    COMMAND_EXPAND_LISTS
    VERBATIM
  )

  add_dependencies(${BINARY_NAME} rust_bridge_build)
endif()

set(RUST_BRIDGE_LIB "${RUST_TARGET_DIR}/${RUST_BUILD_PROFILE}/bridge.dll")
set(RUST_SIDECAR_BIN "${RUST_TARGET_DIR}/${RUST_BUILD_PROFILE}/deepin-ports-installer-helper.exe")
