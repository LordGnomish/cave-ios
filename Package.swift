// swift-tools-version: 6.0
import PackageDescription
let package=Package(name:"CaveUI",platforms:[.iOS(.v17),.macOS(.v14)],products:[.library(name:"CaveUI",targets:["CaveUI"])],targets:[.target(name:"CaveUI"),.testTarget(name:"CaveUITests",dependencies:["CaveUI"])])
