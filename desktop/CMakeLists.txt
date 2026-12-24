cmake_minimum_required(VERSION 3.21)
project(hypomnema LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)
set(CMAKE_AUTORCC ON)
if(NOT CMAKE_BUILD_TYPE)
  set(CMAKE_BUILD_TYPE Release)
endif()

find_package(Qt6 REQUIRED COMPONENTS Core Gui Network Qml Quick QuickControls2 DBus Test)

# Everything but main.cpp, shared by the app and the tests, so each source
# compiles once and a new file in src/ needs no line here.
file(GLOB hypomnema_sources CONFIGURE_DEPENDS src/*.cpp src/*.h)
list(REMOVE_ITEM hypomnema_sources ${CMAKE_SOURCE_DIR}/src/main.cpp)
add_library(hypomnema_core STATIC ${hypomnema_sources})
target_include_directories(hypomnema_core PUBLIC src)
target_link_libraries(hypomnema_core PUBLIC
  Qt6::Core Qt6::Gui Qt6::Network Qt6::Qml Qt6::Quick Qt6::QuickControls2 Qt6::DBus)
target_compile_options(hypomnema_core PUBLIC -Wall -Wextra)

add_executable(hypomnema src/main.cpp src/resources.qrc)
target_link_libraries(hypomnema PRIVATE hypomnema_core)

# The tests load the real Main.qml, so they carry the resources too.
enable_testing()
add_executable(hypomnema_tests tests/hypomnema_tests.cpp src/resources.qrc)
target_link_libraries(hypomnema_tests PRIVATE hypomnema_core Qt6::Test)
add_test(NAME hypomnema_tests COMMAND hypomnema_tests)
set_tests_properties(hypomnema_tests PROPERTIES ENVIRONMENT QT_QPA_PLATFORM=offscreen)
find_program(DBUS_SESSION dbus-run-session REQUIRED)
find_program(NOTIFY_SEND notify-send REQUIRED)
add_executable(hypomnema_services tests/services.cpp)
target_link_libraries(hypomnema_services PRIVATE hypomnema_core Qt6::Test)
add_test(NAME hypomnema_services COMMAND ${DBUS_SESSION} -- ${CMAKE_COMMAND} -E env
    HYPO_PRIVATE_TEST_BUS=1 $<TARGET_FILE:hypomnema_services>)

# `cmake --install build --prefix ~/.local` puts the app in the launcher
# before it is packaged; a package installs the same files under /usr.
include(GNUInstallDirs)
install(TARGETS hypomnema RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR})
find_program(RSVG_CONVERT rsvg-convert REQUIRED)
add_custom_command(OUTPUT ${CMAKE_CURRENT_BINARY_DIR}/hypomnema.png
  COMMAND ${RSVG_CONVERT} -w 128 -h 128 -o hypomnema.png ${CMAKE_CURRENT_SOURCE_DIR}/share/hypomnema.svg
  DEPENDS share/hypomnema.svg VERBATIM)
add_custom_target(launcher_icon ALL DEPENDS ${CMAKE_CURRENT_BINARY_DIR}/hypomnema.png)
# Resolve the prefix at install time, including when passed to cmake --install.
install(CODE "configure_file(\"${CMAKE_CURRENT_SOURCE_DIR}/share/hypomnema.desktop.in\"
                             \"${CMAKE_CURRENT_BINARY_DIR}/hypomnema.desktop\" @ONLY)")
install(FILES ${CMAKE_CURRENT_BINARY_DIR}/hypomnema.desktop DESTINATION ${CMAKE_INSTALL_DATADIR}/applications)
install(FILES ${CMAKE_CURRENT_BINARY_DIR}/hypomnema.png DESTINATION ${CMAKE_INSTALL_DATADIR}/icons/hicolor/128x128/apps)
install(FILES share/hypomnema.svg DESTINATION ${CMAKE_INSTALL_DATADIR}/icons/hicolor/scalable/apps)
install(FILES ../LICENSE LICENSE.omarchy ../NOTICES.org DESTINATION ${CMAKE_INSTALL_DATADIR}/licenses/hypomnema)
install(FILES ../src/web/space-grotesk-OFL.txt ../src/web/manrope-OFL.txt ../src/web/ibm-plex-mono-OFL.txt
        DESTINATION ${CMAKE_INSTALL_DATADIR}/licenses/hypomnema)
