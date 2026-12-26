cmake_minimum_required(VERSION 3.20)
project(omarchy-navigation LANGUAGES CXX)
find_package(Qt6 REQUIRED COMPONENTS Gui)

set(CMAKE_AUTOMOC ON)
add_library(omarchy-navigation MODULE navigation.cpp)
target_link_libraries(omarchy-navigation PRIVATE Qt6::Gui)
set_target_properties(omarchy-navigation PROPERTIES LIBRARY_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/generic")
install(TARGETS omarchy-navigation DESTINATION generic)

enable_testing()
add_executable(test-navigation test.cpp)
target_link_libraries(test-navigation PRIVATE Qt6::Gui)
add_test(NAME navigation COMMAND test-navigation)
set_tests_properties(navigation PROPERTIES ENVIRONMENT
    "QT_QPA_PLATFORM=offscreen;QT_PLUGIN_PATH=${CMAKE_BINARY_DIR}:$ENV{QT_PLUGIN_PATH};QT_QPA_GENERIC_PLUGINS=omarchy-navigation")
