# Build the Rust `bridge` cdylib from the repository Cargo workspace and expose
# its output path via `RUST_BRIDGE_LIB` for bundle installation.
# Set `SKIP_RUST_BUILD=1` to reuse prebuilt artifacts in `target/{debug,release}`.

get_filename_component(RUST_WORKSPACE_DIR "${CMAKE_CURRENT_SOURCE_DIR}/../.." ABSOLUTE)

if(DEFINED ENV{CARGO_TARGET_DIR} AND NOT "$ENV{CARGO_TARGET_DIR}" STREQUAL "")
  set(RUST_TARGET_DIR "$ENV{CARGO_TARGET_DIR}")
else()
  set(RUST_TARGET_DIR "${RUST_WORKSPACE_DIR}/target")
endif()

if(CMAKE_BUILD_TYPE MATCHES "Debug")
  set(RUST_BUILD_PROFILE "debug")
  set(RUST_CARGO_ARGS build --manifest-path "${RUST_WORKSPACE_DIR}/Cargo.toml" -p bridge -p sidecar)
else()
  set(RUST_BUILD_PROFILE "release")
  set(RUST_CARGO_ARGS build --manifest-path "${RUST_WORKSPACE_DIR}/Cargo.toml" -p bridge -p sidecar --release)
endif()

if(NOT "$ENV{SKIP_RUST_BUILD}" STREQUAL "1")
  find_program(CARGO_EXECUTABLE cargo REQUIRED)

  add_custom_target(rust_bridge_build ALL
    COMMAND "${CARGO_EXECUTABLE}" ${RUST_CARGO_ARGS}
    WORKING_DIRECTORY "${RUST_WORKSPACE_DIR}"
    COMMENT "Building Rust bridge and sidecar crates (${RUST_BUILD_PROFILE})"
    VERBATIM
  )

  add_dependencies(${BINARY_NAME} rust_bridge_build)
endif()

set(RUST_BRIDGE_LIB "${RUST_TARGET_DIR}/${RUST_BUILD_PROFILE}/libbridge.so")
set(RUST_SIDECAR_BIN "${RUST_TARGET_DIR}/${RUST_BUILD_PROFILE}/deepin-ports-installer-helper")
