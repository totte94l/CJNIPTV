# The downloadable Windows bundle is built in Release mode. Install only the
# compiler's redistributable x64 runtime, never Debug_NonRedist or System32 DLLs.
# Windows 10/11 service the Universal CRT as an OS component.
set(CMAKE_INSTALL_SYSTEM_RUNTIME_LIBS_SKIP TRUE)
set(CMAKE_INSTALL_DEBUG_LIBRARIES FALSE)
set(CMAKE_INSTALL_DEBUG_LIBRARIES_ONLY FALSE)
set(CMAKE_INSTALL_UCRT_LIBRARIES FALSE)
include(InstallRequiredSystemLibraries)
if(CMAKE_INSTALL_SYSTEM_RUNTIME_LIBS)
  install(PROGRAMS ${CMAKE_INSTALL_SYSTEM_RUNTIME_LIBS}
    DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
    CONFIGURATIONS Release Profile
    COMPONENT Runtime)
endif()
install(FILES "${CMAKE_CURRENT_LIST_DIR}/WINDOWS-README.txt"
  DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
  CONFIGURATIONS Release Profile
  COMPONENT Runtime)
