# Replaces the 2023 mpv library that media_kit ships with a newer one.
# The version and checksum are fixed, so every build gets the same file.
# To update: choose an "mpv-dev-lgpl-x86_64" file from github.com/zhongfly/mpv-winbuild,
# change these three lines, and run tool/integration.ps1.
set(MPV_TAG "2026-12-29-58b912f0c0")
set(MPV_NAME "mpv-dev-lgpl-x86_64-20261229-git-58b912f0c0")
set(MPV_SHA256 "82862d7fe56656b42ee7fcb1645424a489803aef7e033ac8c7a40c4bfe8ecfa0")

set(MPV_ARCHIVE "${CMAKE_BINARY_DIR}/${MPV_NAME}.7z")
set(MPV_FOLDER "${CMAKE_BINARY_DIR}/${MPV_NAME}")

# Does nothing when the right file is already there. Stops the build if the checksum is wrong.
file(DOWNLOAD "https://github.com/zhongfly/mpv-winbuild/releases/download/${MPV_TAG}/${MPV_NAME}.7z"
  "${MPV_ARCHIVE}" EXPECTED_HASH "SHA256=${MPV_SHA256}" TLS_VERIFY ON)

if(NOT EXISTS "${MPV_FOLDER}/libmpv-2.dll")
  file(MAKE_DIRECTORY "${MPV_FOLDER}")
  execute_process(COMMAND "${CMAKE_COMMAND}" -E tar xf "${MPV_ARCHIVE}"
    WORKING_DIRECTORY "${MPV_FOLDER}" RESULT_VARIABLE MPV_RESULT)
  if(NOT MPV_RESULT EQUAL 0 OR NOT EXISTS "${MPV_FOLDER}/libmpv-2.dll")
    file(REMOVE_RECURSE "${MPV_FOLDER}")
    message(FATAL_ERROR "Could not unpack ${MPV_ARCHIVE}")
  endif()
endif()

install(FILES "${MPV_FOLDER}/libmpv-2.dll" DESTINATION "${INSTALL_BUNDLE_LIB_DIR}" COMPONENT Runtime)
