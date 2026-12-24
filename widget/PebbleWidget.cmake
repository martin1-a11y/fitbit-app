
# --- Home-Bildschirm-Widget (angehängt von einbauen.sh) ---
add_executable(PebbleWidget MACOSX_BUNDLE Widget/PebbleWidget.swift WidgetDaten.swift)
target_link_libraries(PebbleWidget PRIVATE "-framework WidgetKit" "-framework SwiftUI" "-framework AppIntents")
set_target_properties(PebbleWidget PROPERTIES
    BUNDLE_EXTENSION "appex"
    XCODE_PRODUCT_TYPE "com.apple.product-type.app-extension"
    XCODE_EXPLICIT_FILE_TYPE "wrapper.app-extension"
    MACOSX_BUNDLE_INFO_PLIST "${CMAKE_CURRENT_SOURCE_DIR}/Widget/Info.plist"
    XCODE_ATTRIBUTE_PRODUCT_BUNDLE_IDENTIFIER "de.fitbittimer.app.widget"
    XCODE_ATTRIBUTE_SWIFT_VERSION "5.0"
    XCODE_ATTRIBUTE_CODE_SIGN_ENTITLEMENTS "${CMAKE_CURRENT_SOURCE_DIR}/Widget/PebbleWidget.entitlements"
    XCODE_ATTRIBUTE_CODE_SIGN_STYLE "Automatic"
    XCODE_ATTRIBUTE_DEVELOPMENT_TEAM "${AIR_DEVELOPMENT_TEAM}"
    XCODE_ATTRIBUTE_TARGETED_DEVICE_FAMILY "1"
    XCODE_ATTRIBUTE_APPLICATION_EXTENSION_API_ONLY "YES"
    XCODE_ATTRIBUTE_SKIP_INSTALL "YES"
    XCODE_ATTRIBUTE_GENERATE_INFOPLIST_FILE "NO"
    XCODE_ATTRIBUTE_LD_RUNPATH_SEARCH_PATHS "@executable_path/Frameworks @executable_path/../../Frameworks"
)
target_link_libraries(Pebble PRIVATE "-framework WidgetKit")
add_dependencies(Pebble PebbleWidget)
set_target_properties(Pebble PROPERTIES XCODE_EMBED_APP_EXTENSIONS PebbleWidget)
