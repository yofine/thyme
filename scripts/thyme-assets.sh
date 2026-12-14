#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
src=docs/brand/thyme-simple/Concept.swift
# Export only individual art layers from the original design's drawing functions.
{
sed '/^func chrome()/,$d' "$src" | sed 's@let root=.*@let root=URL(fileURLWithPath:FileManager.default.currentDirectoryPath+"/ios/Starlight/Assets.xcassets")@;s@let parent=.*@let parent=URL(fileURLWithPath:FileManager.default.currentDirectoryPath+"/docs/brand/herbs")@'
sed -n '/^func orb(/,/^}/p' "$src"
cat <<'SWIFT'
func asset(_ name:String,_ w:CGFloat,_ h:CGFloat,_ draw:()->Void)throws {
 let folder=name+".imageset"
 try FileManager.default.createDirectory(at:root.appendingPathComponent(folder),withIntermediateDirectories:true)
 let b=begin(w,h);draw();try end(b,folder+"/art")
 try #"{"images":[{"filename":"art.png","idiom":"universal","scale":"1x"}],"info":{"author":"xcode","version":1}}"#.write(to:root.appendingPathComponent(folder+"/Contents.json"),atomically:true,encoding:.utf8)
}
for i in 0...3 {
 try asset("Light\(i)",780,1688){place(0,0,2){environment(i)}}
 try asset("Herb\(i)",600,600){art(marks[i],0,0,600)}
 let folder=["AppIcon","Leaves","Branch","Bloom"][i]+".appiconset"
 try FileManager.default.createDirectory(at:root.appendingPathComponent(folder),withIntermediateDirectories:true)
 let b=begin(1024,1024);ink(rect(0,0,1024,1024),col(ivory));art(icons[i],0,0,1024);try end(b,folder+"/AppIcon")
 try #"{"images":[{"filename":"AppIcon.png","idiom":"universal","platform":"ios","size":"1024x1024"}],"info":{"author":"xcode","version":1}}"#.write(to:root.appendingPathComponent(folder+"/Contents.json"),atomically:true,encoding:.utf8)
}
for i in 0...1 {try asset("Dew\(i)",360,360){place(0,0,3){orb(60,60,45,"",i==1)}}}
SWIFT
} | swift -O -
