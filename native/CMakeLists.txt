set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)

add_library(mlstudio_core SHARED core/tensor_bounds.cpp)
target_include_directories(mlstudio_core PUBLIC include)
target_compile_definitions(mlstudio_core PRIVATE MLSTUDIO_BUILDING)
set_target_properties(mlstudio_core PROPERTIES
  CXX_VISIBILITY_PRESET hidden
  VERSION 0.1.0
  SOVERSION 1)
if(MSVC)
  target_compile_options(mlstudio_core PRIVATE /W4 /WX)
else()
  target_compile_options(mlstudio_core PRIVATE -Wall -Wextra -Wpedantic -Werror)
endif()

if(BUILD_TESTING)
  add_executable(tensor_bounds_test tests/tensor_bounds_test.cpp)
  target_link_libraries(tensor_bounds_test PRIVATE mlstudio_core)
  add_test(NAME tensor_bounds COMMAND tensor_bounds_test)
endif()
