// swift-tools-version: 6.0
import PackageDescription
let package = Package(name:"QuotaBar",platforms:[.macOS(.v14)], dependencies:[
.package(url:"https://github.com/groue/GRDB.swift.git",from:"7.0.0")
],targets:[
.executableTarget(name:"QuotaBar",dependencies:[.product(name:"GRDB",package:"GRDB.swift")],path:"QuotaBar"),
.testTarget(name:"QuotaBarTests",dependencies:["QuotaBar"],path:"Tests")
])
