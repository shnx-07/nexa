cmake_minimum_required(VERSION 3.16)
project(nexa_picker LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)
set(CMAKE_BUILD_RPATH "$ORIGIN")

find_package(Qt6 REQUIRED COMPONENTS Core Gui Quick Qml Concurrent)

qt_add_qml_module(nexapicker
    URI Nexa.Picker
    VERSION 1.0
    OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/Nexa/Picker"
    SOURCES
        nexa_picker.hpp
        nexa_picker.cpp
)

target_link_libraries(nexapicker PRIVATE
    Qt6::Core
    Qt6::Gui
    Qt6::Quick
    Qt6::Qml
    Qt6::Concurrent
)
