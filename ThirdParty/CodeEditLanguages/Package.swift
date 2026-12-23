// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "CodeEditLanguages",
    platforms: [.macOS(.v13), .iOS("18.0")],
    products: [
        .library(
            name: "CodeEditLanguages",
            targets: ["CodeEditLanguages"]
        ),
    ],
    dependencies: [
        .package(
            url: "https://github.com/ChimeHQ/SwiftTreeSitter.git",
            revision: "08ef81eb8620617b55b08868126707ad72bf754f"
        ),
    ],
    targets: [
        .target(
            name: "TreeSitterSQL",
            path: "Sources/TreeSitterSQL",
            publicHeadersPath: "include",
            cSettings: [
                .headerSearchPath("tree_sitter")
            ]
        ),
        .target(
            name: "TreeSitterJSON",
            path: "Sources/TreeSitterJSON",
            publicHeadersPath: "include",
            cSettings: [
                .headerSearchPath("tree_sitter")
            ]
        ),
        .target(
            name: "CodeEditLanguages",
            dependencies: [
                "SwiftTreeSitter",
                "TreeSitterSQL",
                "TreeSitterJSON",
            ],
            resources: [
                .copy("Resources/tree-sitter-sql"),
                .copy("Resources/tree-sitter-json")
            ]
        ),
    ]
)
