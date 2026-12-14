import AppKit
let root=URL(fileURLWithPath:#filePath).deletingLastPathComponent()
try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
func col(_ s:String,_ a:CGFloat=1)->NSColor {
 let i=Int(s,radix:16)!
 return NSColor(srgbRed:CGFloat(i>>16)/255,green:CGFloat((i>>8)&255)/255,blue:CGFloat(i&255)/255,alpha:a)
}
func begin(_ w:CGFloat,_ h:CGFloat)->NSImage {
 let v=NSImage(size:.init(width:w,height:h))
 v.lockFocus()
 var t=AffineTransform()
 t.translate(x:0,y:h); t.scale(x:1,y:-1); (t as NSAffineTransform).concat()
 NSGraphicsContext.current!.imageInterpolation = .high
 return v
}
func end(_ v:NSImage,_ name:String) throws {
 v.unlockFocus()
 try NSBitmapImageRep(data:v.tiffRepresentation!)!.representation(using:.png,properties:[:])!.write(to:root.appendingPathComponent(name+".png"))
}
func rect(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat,_ r:CGFloat=0)->NSBezierPath {
 NSBezierPath(roundedRect:.init(x:x,y:y,width:w,height:h),xRadius:r,yRadius:r)
}
func ink(_ p:NSBezierPath,_ c:NSColor){c.setFill();p.fill()}
func outline(_ p:NSBezierPath,_ c:NSColor,_ w:CGFloat=1){c.setStroke();p.lineWidth=w;p.stroke()}
func place(_ x:CGFloat,_ y:CGFloat,_ scale:CGFloat=1,_ draw:()->Void){
 NSGraphicsContext.saveGraphicsState()
 var t=AffineTransform(); t.translate(x:x,y:y);t.scale(scale); (t as NSAffineTransform).concat()
 draw()
 NSGraphicsContext.restoreGraphicsState()
}
func type(_ s:String,_ x:CGFloat,_ y:CGFloat,_ size:CGFloat,_ c:NSColor,_ font:String="",_ k:CGFloat=0,_ align:CGFloat=0.5){
 let f = NSFont(name:font,size:size) ?? NSFont.systemFont(ofSize:size,weight:font=="medium" ? .medium : font=="bold" ? .semibold : .regular)
 let a:[NSAttributedString.Key:Any]=[.font:f,.foregroundColor:c,.kern:k]
 let str = s as NSString
 let sz=str.size(withAttributes:a)
 place(x,y){var t=AffineTransform();t.scale(x:1,y:-1);(t as NSAffineTransform).concat()
 str.draw(at:NSPoint(x:-align*sz.width,y:-sz.height/2),withAttributes:a)}
}
let dark="34372C",ivory="F7F5EE"
func art(_ svg:String,_ x:CGFloat,_ y:CGFloat,_ size:CGFloat){
 let img = NSImage(data:Data(svg.utf8))!
 place(x,y+size){var t=AffineTransform();t.scale(x:1,y:-1);(t as NSAffineTransform).concat()
 img.draw(in:.init(x:0,y:0,width:size,height:size))}
}
func word(_ s:String, _ x:CGFloat,_ y:CGFloat,_ size:CGFloat,_ emph:Bool=true) {
 let kern = -size * 0.043
 let text=NSMutableAttributedString(string:s,attributes:[.font:NSFont(name:"AvenirNext-Medium",size:size)!, .foregroundColor:col(dark), .kern:kern])
 if s=="thyme" && emph { text.addAttribute(.font,value:NSFont(name:"AvenirNext-DemiBold",size:size)!,range:NSRange(location:3,length:2)) }
 place(x,y){var t=AffineTransform();t.scale(x:1,y:-1);(t as NSAffineTransform).concat()
 let b=text.size()
 text.draw(at:NSPoint(x:-(b.width-kern)/2,y:-b.height/2+size*0.03))}
}
func gradient(_ path:NSBezierPath,_ a:NSColor,_ b:NSColor,_ y:CGFloat,_ end:CGFloat){
 NSGraphicsContext.saveGraphicsState(); path.addClip()
 NSGradient(starting:a,ending:b)!.draw(from:NSPoint(x:185,y:y),to:NSPoint(x:185,y:end),options:[.drawsAfterEndingLocation,.drawsBeforeStartingLocation])
 NSGraphicsContext.restoreGraphicsState()
}
func symbol(_ name:String,_ x:CGFloat,_ y:CGFloat,_ size:CGFloat,_ color:NSColor,_ weight:NSFont.Weight = .regular) {
 let spec=NSImage.SymbolConfiguration(pointSize:size,weight:weight).applying(.init(paletteColors:[color]))
 guard let im=NSImage(systemSymbolName:name,accessibilityDescription:nil)?.withSymbolConfiguration(spec) else{return}
 place(x,y){var t=AffineTransform();t.scale(x:1,y:-1);(t as NSAffineTransform).concat()
 im.draw(in:NSRect(x:-im.size.width/2,y:-im.size.height/2,width:im.size.width,height:im.size.height))}
}
let parent=root.deletingLastPathComponent().appendingPathComponent("herbs")
let icons=try (1...4).map{try String(contentsOf:parent.appendingPathComponent("growth/icon-\($0).svg"),encoding:.utf8)}
let marks=icons.map{$0.replacingOccurrences(of:"<rect width='100' height='100' fill='#F7F5EE'/>",with:"").replacingOccurrences(of:"translate(13 13) scale(.74)",with:"scale(1)")}
let graphite=col("262C25"), muted=col("687067"), accent=col("415C43"), chalk=col("FBFBF7")
let palettes=[
 ["FBFBF5","CDDDB1","F8EDBA","AECBB7","405E43","春","新叶"],
 ["F9FBF7","95C7B8","FCF4BD","A8DADB","22584F","夏","长日"],
 ["FDFAF4","E9BF93","FFF0BC","D99C79","884932","秋","熟成"],
 ["FAFAFD","CED3EE","F4E6DD","A8C4D7","485975","冬","休眠"]]
let W:CGFloat=390,H:CGFloat=844
func label(_ s:String,_ x:CGFloat,_ y:CGFloat,_ size:CGFloat=16,_ color:NSColor=graphite,_ f:String="",_ a:CGFloat=0){ type(s,x,y,size,color,f,0,a) }
func dot(_ x:CGFloat,_ y:CGFloat,_ r:CGFloat,_ c:NSColor){ink(rect(x-r,y-r,2*r,2*r,r),c)}
func glow(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat,_ angle:CGFloat,_ c:NSColor){
 place(x,y) {
 var t=AffineTransform();t.rotate(byRadians:angle);t.scale(x:w,y:h);(t as NSAffineTransform).concat()
 let g=NSGradient(colors:[c,c.withAlphaComponent(c.alphaComponent*0.64),c.withAlphaComponent(0)],atLocations:[0,0.45,1],colorSpace:.sRGB)!
 g.draw(fromCenter:.zero,radius:0,toCenter:.zero,radius:1,options:[])
 }
}
func shadow(_ dy:CGFloat,_ blur:CGFloat,_ opacity:CGFloat,_ drawing:()->Void){
 place(0,0){let s=NSShadow();s.shadowColor=col("223723",opacity);s.shadowBlurRadius=blur*3;s.shadowOffset=NSSize(width:0,height:-dy*3);s.set();drawing()}
}
func noise(_ power:CGFloat){
 let w=1170,h=2532
 let b=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:w,pixelsHigh:h,bitsPerSample:8,samplesPerPixel:1,hasAlpha:false,isPlanar:false,colorSpaceName:.deviceWhite,bytesPerRow:w,bitsPerPixel:8)!
 var seed:UInt32=37
 let d=b.bitmapData!
 for i in 0..<(w*h){seed=seed &* 1664525 &+ 1013904223; d[i]=UInt8(seed>>24)}
 place(0,0){
 let ctx=NSGraphicsContext.current!.cgContext
 ctx.setBlendMode(.softLight);ctx.setAlpha(power)
 ctx.draw(b.cgImage!,in:CGRect(x:0,y:0,width:W,height:H))
 }
}
func environment(_ season:Int=0,_ strength:CGFloat=1){
 let p=palettes[season],base=col(p[0])
 ink(rect(0,0,W,H),base)
 let c=col(p[1]),sun=col(p[2]),sky=col(p[3]),deep=col(p[4])
 glow(0,670,330,456,-0.45,c)
 glow(356,716,318,420,0.35,sky)
 glow(338,246,268,360,0.64,sun.withAlphaComponent(0.89))
 glow(12,135,234,405,0.67,sky.withAlphaComponent(0.48))
 glow(128,510,320,105,-0.89,.white.withAlphaComponent(0.67))
 glow(236,542,258,86,-0.87,.white.withAlphaComponent(0.38))
 glow(154,329,187,223,0,base.withAlphaComponent(0.83))
 // Soft, unfocused contact shadows at the edge of the light.
 let shade=deep.withAlphaComponent(0.18)
 let lobes:[(CGFloat,CGFloat,CGFloat,CGFloat,CGFloat)]=[
 (-20,424,82,211,-0.32),(15,560,53,136,-0.9),(63,640,141,52,0.38),(-38,653,139,66,-0.08),(15,792,111,198,-0.67),
 (388,478,52,158,0.51),(396,568,144,49,-0.71),(393,625,99,50,-0.07),(337,790,152,79,-0.9),
 (368,815,111,201,0.58)]
 for (x,y,w,h,r) in lobes{
 glow(x,y,w,h,r,shade)
 }
 glow(232,783,279,110,-0.67,sun.withAlphaComponent(0.55))
 if strength<1 {
 gradient(rect(0,0,W,H),base.withAlphaComponent(1-strength*0.2),base.withAlphaComponent(1-strength),520,827)
 }
 noise(0.115)
}
func glass(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat,_ fill:CGFloat=0.42,_ r:CGFloat?=nil){
 let shape=rect(x,y,w,h,r ?? h/2)
 shadow(4,12,0.105){ink(shape,col("FFFFFF",fill))}
 gradient(shape,col("FFFFFF",0.34),col("F5F5EA",0.04),y,y+h)
 outline(shape,col("FFFFFF",0.85),1.1)
 outline(rect(x+1.25,y+1.25,w-2.5,h-2.5,(r ?? h/2)-1.25),col("FFFFFF",0.25),0.7)
}
func chrome(){
 type("9:41",57,28,16,.black,"bold",-0.35)
 ink(rect(137,12,116,33,17),.black)
 symbol("cellularbars",281,28,13,.black)
 symbol("wifi",304,28,13,.black,.semibold)
 symbol("battery.100percent",333,28,17,.black)
 ink(rect(131,830,128,4.5,3),col("151813",0.91))
}
func top(_ mode:String){
 if mode=="plant"{
 symbol("clock.arrow.circlepath",34,87,19,graphite,.medium)
 word("thyme",195,83,23)
 symbol("magnifyingglass",354,87,19,graphite,.medium)
 } else {
 symbol(mode=="resources" ? "magnifyingglass":"sidebar.left",34,87,20,graphite)
 symbol("gearshape",356,87,20,graphite)
 if mode=="chat"{
 word("thyme",195,83,23)
 }
 }
}
func tabs(_ active:Int,_ season:Int=0,_ stage:Int=1){
 let tint=col(palettes[season][4])
 glass(81,742,228,61,0.31)
 let x=121+CGFloat(active)*74
 ink(rect(x-34,747,68,51,26),col("FFFFFF",0.68))
 outline(rect(x-34,747,68,51,26),col("FFFFFF",0.76),0.65)
 symbol(active==0 ? "bubble.left.fill":"bubble.left",121,773,21,active==0 ? tint:graphite)
 symbol(active==2 ? "cloud.fill":"cloud",269,773,21,active==2 ? tint:graphite)
 let tone=active==1 ? "#415C43":"#262C25"
 let fill=active==1 ? tone:"none"
 let leaf=stage>=2 ? "<path d='M12 10 Q13 3 8 1 Q6 6 12 10Z'/>":""
 let pot="<svg xmlns='http://www.w3.org/2000/svg' width='128' height='128' viewBox='0 0 24 24'><g fill='none' stroke='"+tone+"' stroke-width='1.65' stroke-linecap='round' stroke-linejoin='round'><path d='M12 14V11 C12 6 8 4 3 4 C3 9 6.5 11.5 12 11.5 M12 10 C12 5 15.5 2.5 21 2.5 C21 8 17.5 10 12 10Z'/>"+leaf+"<path fill='"+fill+"' d='M5.5 14 H18.5 L17.1 20.2 Q16.8 22 15 22 H9 Q7.2 22 6.9 20.2 Z'/></g></svg>"
 art(pot,182,760,26)
}
func composer(_ season:Int){
 glass(17,660,356,54,0.85)
 symbol("plus",44,687,20,graphite)
 label("发消息给 thyme",70,687,16,col("777D73"))
 dot(346,687,19,col(palettes[season][4]))
 symbol("arrow.up",346,687,18,.white,.semibold)
 tabs(0,season)
}
func home(_ i:Int){
 environment(i)
 top("home")
 art(marks[1],158,283,74)
 word("thyme",195,379,39)
 composer(i)
}
func rule(_ y:CGFloat,_ x:CGFloat=24,_ end:CGFloat=366){
 ink(rect(x,y,end-x,0.75),col("2C3E2E",0.11))
}
func orb(_ x:CGFloat,_ y:CGFloat,_ r:CGFloat,_ name:String="",_ focus:Bool=false){
 place(x,y,r/45){
 let e=rect(-45,-45,90,90,45)
 shadow(5,12,0.105){ink(e,col("FFFFFF",0.23))}
 place(0,0){
 e.addClip()
 gradient(e,col("FFFFFF",0.5),col(focus ? "ADA55E":"829981",0.13),-45,38)
 glow(-23,-30,40,48,-0.55,col("FFFFFF",0.88))
 glow(16,39,37,15,-0.54,col("FFFFFF",0.96))
 glow(10,37,37,25,-0.15,col(focus ? "FFE69A":"F6FFD9",0.88))
 glow(-37,22,10,22,-0.44,col("FFFFFF",0.69))
 glow(43,-6,12,26,0.4,col("FAFFFF",0.81))
 let p=NSBezierPath()
 p.move(to:.init(x:-36,y:-17))
 p.curve(to:.init(x:-12,y:-38),controlPoint1:.init(x:-30,y:-29),controlPoint2:.init(x:-23,y:-35))
 p.lineCapStyle = .round;outline(p,col("FFFFFF",0.95),3.6)
 dot(-6,-40,1.7,.white)
 }
 outline(e,col("FFFFFF",0.88),1.1)
 }
 if !name.isEmpty {type(name,x,y,r>40 ? 16:14,graphite,"medium")}
}
func plant(_ state:Int,_ season:Int=0) {
 environment(season);top("plant")
 let tint=col(palettes[season][4])
 let review=state==1, grown=state==3, scrolled=state==4 || state==5
 let stage=grown ? 2:1
 if scrolled{
 feed(138,state,season)
 }else{
 let y:CGFloat=review ? 326:grown ? 373:307
 let size:CGFloat=grown ? 188:154
 glow(195,y+size*0.59,94,11,0,col("48512F",0.18))
 glow(195,y+size*0.59,47,5,0,col("48512F",0.12))
 if grown{glow(158,y-35,118,105,0,col("FEFFE0"))}
 art(marks[stage],195-size/2,y-size/2,size)
 if state<2 {orb(130,review ? 170:168,review ? 48:40,"写作",true)}
 orb(303,grown ? 236:204,35,"音乐")
 orb(66,grown ? 324:287,30,"运动")
 if state==2{
 for (x0,y0,r) in [(130,165,2),(148,179,4),(168,188,6),(191,194,8),(208,209,11),(221,231,18)]{orb(CGFloat(x0),CGFloat(y0),CGFloat(r),"",true)}
 glow(219,254,41,44,0,col("FDFFBD",0.91))
 }
 if grown {
 for (x0,y0,r) in [(129,293,11),(102,351,7),(179,312,8),(269,392,9)]{symbol("sparkle",CGFloat(x0),CGFloat(y0),CGFloat(r),col("758747"))}
 type("相伴第 52 天",195,534,14,muted,"medium")
 type("长出了第一根侧枝",195,577,24,graphite,"bold")
 type("还记得刚长出两片叶子的时候吗？",195,616,15,tint)
 ink(rect(99,657,192,52,26),tint)
 type("查看生长记录",195,683,16,.white,"medium")
 }else if review {
 glass(17,456,356,244,0.78,32)
 label("来自今天的对话",42,490,14,muted)
 symbol("xmark",338,490,14,muted)
 label("每周三下午留给自己写作。",42,535,20,graphite,"bold")
 label("浇灌后，thyme 会在安排日程时记住它。",42,572,14,muted)
 label("编辑",45,643,15,tint,"medium")
 label("忽略",110,643,15,muted)
 ink(rect(178,617,169,52,26),tint)
 symbol("drop.fill",216,643,15,.white)
 type("浇灌 thyme",273,643,16,.white,"medium")
 }else{
 type(state==2 ? "记住了，周三下午留给你写作。":"展叶    ·    相伴第 38 天",195,433,14,tint,"medium",0.25)
 feed(500,state,season)
 }
 }
 tabs(1,season,stage)
}
func feed(_ top:CGFloat,_ state:Int,_ season:Int){
 let files=state==5, compact=state==4 || files
 let tint=col(palettes[season][4])
 place(0,top){
 gradient(rect(0,-48,390,900),col("FFFFFF",0),col("FFFFFF",0.28),-48,117)
 label("记忆",24,0,files ? 16:23,files ? muted:graphite,files ? "":"bold")
 label("文件",96,0,files ? 23:16,files ? graphite:muted,files ? "bold":"")
 label("图片",166,0,16,muted)
 symbol(files ? "plus":"slider.horizontal.3",352,0,17,graphite)
 rule(29,24,366)
 ink(rect(files ? 97:25,27,44,2.5,1.25),tint)
 let stories=[("每周三下午留给自己写作。","今天  09:41","写作"),("喝拿铁喜欢换成燕麦奶。","上周五","口味"),("晚上十一点后不安排工作。","上周二","作息"),("旅行时喜欢沿着河边散步。","12 月 3 日","出行"),("读书笔记按主题整理。","11 月 26 日","阅读"),("习惯在周日晚上安排下一周。","11 月 18 日","日程")]
 let items=[("周三写作提纲.md","云电脑    ·    09:40","MD"),("采访摘录.txt","来自对话    ·    08:26","TXT"),("城市漫步手册.pdf","来自对话    ·    昨天","PDF"),("参考书目.md","云电脑    ·    周一","MD"),("读书笔记.md","云电脑    ·    上周五","MD"),("旅行清单.txt","来自对话    ·    上周二","TXT")]
 let count=compact ? 6:2
 for i in 0..<count{
 let y=74+CGFloat(i)*88
 if files{
 let f=items[i]
 paper(25,y-24,f.2)
 label(f.0,81,y-12,16,graphite,"medium")
 label(f.1,81,y+13,13,muted)
 symbol("ellipsis",351,y,17,muted)
 }else{
 let t=stories[state==0 ? i+1:i]
 label(t.0,24,y-12,16.5,graphite,"medium")
 label(t.1+"    ·    "+t.2,24,y+15,13,muted)
 symbol("chevron.right",353,y,12,muted)
 }
 if i<count-1{rule(y+44,files ? 81:24,366)}
 }
 }
}
func message(_ y:CGFloat, _ mine:Bool, _ lines:[String], _ grouped:Bool=false) {
 let font=NSFont.systemFont(ofSize:16.5)
 let width=ceil(lines.map{($0 as NSString).size(withAttributes:[.font:font]).width}.max()!)+32
 let height=CGFloat(lines.count-1)*24+44
 let x=mine ? 371-width:19
 let shape=NSBezierPath()
 let r:CGFloat=21,small:CGFloat=grouped ? r:7
 let left=mine ? r:small,right=mine ? small:r
 let x2=x+width,y2=y+height
 shape.move(to:.init(x:x+r,y:y))
 shape.appendArc(from:.init(x:x2,y:y),to:.init(x:x2,y:y2),radius:r)
 shape.appendArc(from:.init(x:x2,y:y2),to:.init(x:x,y:y2),radius:right)
 shape.appendArc(from:.init(x:x,y:y2),to:.init(x:x,y:y),radius:left)
 shape.appendArc(from:.init(x:x,y:y),to:.init(x:x2,y:y),radius:r)
 shape.close()
 if !mine{shadow(1,2,0.047){ink(shape,.white)}}else{ink(shape,col("DAEACE"))}
 for (i,line) in lines.enumerated(){label(line,x+16,y+22+24*CGFloat(i),16.5)}
}
func chat(_ menu:Bool=false,_ typing:Bool=false){
 environment(0,0.66)
 gradient(rect(0,0,W,H),col("C1CFC2",0.19),col("F2ECCF",0.05),0,680)
 top("chat")
 place(0,0){
 rect(0,117,390,535).addClip()
 place(0,typing ? -71:0){
 type("昨天  21:16",195,134,13,muted)
 if !typing{message(155,true,["明天下午有空写点东西吗？"])}
 message(211,false,["午饭后一直到六点都空着。"],true)
 message(261,false,["给你留两点到四点？"])
 message(317,true,["好呀，先留两小时"])
 type("今天  09:32",195,394,13,muted)
 message(416,true,["以后每周三下午都留给我写作吧"])
 message(472,false,["好，那周三就是写作日了。"])
 message(529,true,["帮我打开上次的提纲吧"])
 message(584,false,["打开啦，在云电脑上。"])
 }
 }
 if typing{return}
 composer(0)
 if menu {
 ink(rect(0,0,390,844),col("1D251B",0.24))
 shadow(6,18,0.16){message(416,true,["以后每周三下午都留给我写作吧"])}
 glass(175,171,196,232,0.998,22)
 for (i,item) in [("复制","doc.on.doc"),("回复","arrowshape.turn.up.left"),("生成记忆气泡","leaf"),("转发","arrowshape.turn.up.right"),("删除","trash")].enumerated(){
 let y=195+CGFloat(i)*46
 let c=i==4 ? col("BD4036"):graphite
 label(item.0,194,y,16,c)
 symbol(item.1,339,y,16,c)
 if i<4{rule(y+23,193,354)}
 }
 }
}
func paper(_ x:CGFloat,_ y:CGFloat,_ kind:String){
 let tone=kind=="PDF" ? col("A15A43"):kind=="TXT" ? col("566F84"):accent
 ink(rect(x,y,39,47,7),tone.withAlphaComponent(0.10))
 for (i,w) in [22,22,14].enumerated(){
 ink(rect(x+8,y+10+CGFloat(i)*5,CGFloat(w),1.45,0.7),tone.withAlphaComponent(0.65))
 }
 type(kind,x+19.5,y+34,10,tone,"bold",0.25)
}
func resources(){
 environment(0,0.73)
 symbol("chevron.left",34,87,18,graphite,.medium)
 type("云端文件",195,87,18,graphite,"bold")
 symbol("plus",305,88,20,graphite)
 symbol("ellipsis.circle",353,88,21,graphite)
 glass(20,133,350,45,0.65)
 symbol("magnifyingglass",44,156,15,muted)
 label("搜索文件或文件夹",64,156,15,muted)
 for (i,name) in ["最近","文件夹","文档","图片"].enumerated(){
 let x=49+CGFloat(i)*81
 if i==0{ink(rect(x-30,201,60,33,17),accent)}
 type(name,x,217,15,i==0 ? .white:muted,"medium")
 }
 let files=[("周三写作提纲.md","09:40     云电脑","MD"),("采访摘录.txt","08:26     来自对话","TXT"),("城市漫步手册.pdf","昨天     来自对话","PDF"),("参考书目.md","周一     云电脑","MD")]
 for (i,f) in files.enumerated(){
 let y=289+CGFloat(i)*82
 paper(25,y-24,f.2)
 label(f.0,81,y-12,16,graphite,"medium")
 label(f.1,81,y+13,13,muted)
 if i>0{outline(rect(337,y-11,22,22,11),col("ABB8A8"),1.4)}
 if i<3{rule(y+40,82,365)}
 }
 dot(348,289,11,accent);symbol("checkmark",348,289,12,.white,.bold)
 ink(rect(20,742,350,54,27),accent)
 type("添加到消息（1）",199,769,16,.white,"medium")
}
func desktop(){
 ink(rect(0,0,352,226),col("CDD7D1"))
 ink(rect(0,0,352,16),col("333C39"))
 label("Applications     Places",8,8,7,.white,"medium")
 type("09:41",176,8,7,.white,"medium")
 symbol("wifi",315,8,7,.white)
 symbol("speaker.wave.2.fill",330,8,7,.white)
 symbol("power",342,8,7,.white)
 shadow(2,5,0.12){ink(rect(9,24,334,194,5),.white)}
 ink(rect(9,24,334,19,5),col("E6E8E6"))
 ink(rect(9,36,334,7),col("E6E8E6"))
 type("周三写作提纲.md",176,33,7.6,graphite,"medium")
 for (i,s) in ["minus","square","xmark"].enumerated(){symbol(s,304+CGFloat(i)*15,33,6,muted)}
 ink(rect(9,43,86,170),col("F1F3F1"))
 label("文件",18,56,7.5,muted,"medium")
 ink(rect(14,65,76,15,3),col("D2E0D5"))
 for (i,s) in ["周三写作提纲.md","采访摘录.txt","参考书目.md"].enumerated(){
 let y=72+CGFloat(i)*18
 symbol("doc",22,y,7,muted)
 label(s,30,y,7.1)
 }
 label("城里的树",114,73,14,graphite,"bold")
 label("写作提纲    /    初稿",114,92,8.3,muted)
 rule(105,114,322)
 for (i,s) in ["01    从窗外的那棵香樟写起","02    沿着梧桐树走到街角","03    树荫下的人"].enumerated(){
 label(s,114,123+CGFloat(i)*22,9)
 }
 ink(rect(186,160,1,13),accent)
 symbol("cursorarrow",259,152,13,graphite)
}
func computer(){
 environment(0,0.81)
 label("云电脑",23,88,26,graphite,"bold")
 symbol("gearshape",353,88,21,graphite)
 dot(30,142,4,col("527E48"));label("已连接",43,142,15,accent,"medium")
 label("02:18",102,142,15,muted)
 type("结束",345,142,15,col("954836"),"medium")
 shadow(3,10,0.10){ink(rect(19,171,352,226,17),.white)}
 place(19,171){rect(0,0,352,226,17).addClip();desktop()}
 outline(rect(19,171,352,226,17),col("4F514D",0.12),0.8)
 for (i,s) in ["cursorarrow","keyboard","plus.magnifyingglass","arrow.up.left.and.arrow.down.right"].enumerated(){
 let x=60+CGFloat(i)*90
 if i==0{dot(x,435,21,col("637D63",0.14))}
 symbol(s,x,435,18,i==0 ? accent:graphite,.medium)
 }
 glass(19,476,352,218,0.34,23)
 symbol("hand.draw",195,565,26,accent)
 type("单指移动光标，双指滚动",195,608,14,muted)
 rule(647,27,363)
 ink(rect(194.5,656,1,26),col("344D39",0.13))
 type("左键",107,670,14,graphite)
 type("右键",283,670,14,graphite)
 tabs(2)
}
func attach(){
 chat()
 ink(rect(0,0,W,H),col("16251B",0.18))
 shadow(0,12,0.11){ink(rect(0,415,W,475,34),col("F9FAF6"))}
 ink(rect(173,425,44,5,3),col("C8CDC5"))
 type("添加到对话",195,462,17,graphite,"bold")
 dot(352,462,14,col("E4E7E0"));symbol("xmark",352,462,12,graphite,.semibold)
 for (i,t) in [("camera","拍照"),("photo.on.rectangle","相册"),("doc","本机文件"),("folder","云端文件")].enumerated(){
 let x=57+CGFloat(i)*92
 dot(x,531,29,col("E5EDDF"))
 symbol(t.0,x,531,22,accent)
 type(t.1,x,581,14,graphite,"medium")
 }
 label("最近使用",24,631,15,muted,"medium")
 paper(25,661,"MD")
 label("周三写作提纲.md",81,673,16,graphite,"medium")
 label("来自云电脑",81,697,13,muted)
 dot(345,684,11,accent);symbol("checkmark",345,684,12,.white,.bold)
 ink(rect(20,742,350,54,27),accent)
 type("添加到消息（1）",199,769,16,.white,"medium")
}
func secondary(_ title:String){
 environment(0,0.78)
 symbol("chevron.left",34,87,18,graphite,.medium)
 type(title,195,87,18,graphite,"bold")
}
func history(){
 secondary("生长记录")
 for (i,n) in ["分枝","展叶","萌芽"].enumerated(){
 let y=212+CGFloat(i)*172
 let yy=y-47
 shadow(3,7,0.12){ink(rect(27,yy,94,94,22),col(ivory))}
 place(27,yy){rect(0,0,94,94,22).addClip();art(icons[2-i],0,0,94)}
 if i<2{ink(rect(73.5,y+58,1,56),col("6C8069",0.34))}
 label(["第 52 天","第 24 天","第 1 天"][i],150,y-34,13,muted)
 label(n,150,y,22,graphite,"bold")
 label(["第一根侧枝长出来了。","新叶慢慢舒展开了。","我们第一次聊天。"][i],150,y+34,15,accent)
 }
 tabs(1,0,2)
}
func detail(){
 secondary("记忆")
 type("编辑",344,87,15,accent)
 orb(195,196,43,"写作",true)
 type("每周三下午留给自己写作。",195,285,21,graphite,"bold")
 type("今天  09:41  ·  已浇灌",195,326,14,muted)
 label("来自对话",25,397,14,muted,"medium")
 symbol("bubble.left",44,447,19,accent)
 label("以后每周三下午都留给我写作吧",78,447,16)
 symbol("chevron.right",352,447,12,muted)
 rule(488)
 label("同一段对话里的文件",25,530,14,muted,"medium")
 paper(25,565,"MD")
 label("周三写作提纲.md",80,577,16,graphite,"medium")
 label("云电脑    ·    09:40",80,602,13,muted)
 type("忘记这条记忆",195,684,15,col("A34335"))
 symbol("chevron.right",352,589,12,muted)
 tabs(1)
}
func draft(){
 chat(false,true)
 glass(17,583,356,131,0.96,27)
 ink(rect(32,597,217,55,13),col("EAF0E6"))
 place(42,605,0.82){paper(0,0,"MD")}
 label("周三写作提纲.md",83,624,14,graphite,"medium")
 symbol("xmark",227,624,11,muted)
 symbol("plus",44,685,20,graphite)
 label("帮我把第二段展开写写",70,685,16)
 ink(rect(232,675,1.5,21),accent)
 dot(346,685,19,accent)
 symbol("arrow.up",346,685,18,.white,.semibold)
 tabs(0)
}
func lineGroup(_ y:CGFloat,_ heights:[CGFloat]){
 let h=heights.reduce(0,+)
 let p=rect(18,y,354,h,22)
 ink(p,col("FFFFFF",0.73));outline(p,col("FFFFFF",0.92),1)
 var dy=y
 for n in heights.dropLast() {dy+=n;rule(dy,36,354)}
}
func toggle(_ x:CGFloat,_ y:CGFloat,_ on:Bool=true){
 ink(rect(x-24,y-14,48,28,14),on ? accent:col("C5CABF"))
 dot(x+(on ? 10:-10),y,11.8,.white)
}
func action(_ text:String,_ y:CGFloat=765){
 ink(rect(21,y-27,348,54,27),accent)
 type(text,195,y,16,.white,"bold")
}
func formRow(_ y:CGFloat,_ title:String,_ value:String="",_ control:String=""){
 label(title,36,y,16,graphite)
 let edge:CGFloat=control.isEmpty ? 353:321
 if !value.isEmpty {label(value,edge,y,15,control=="eye" ? graphite:muted,"",1)}
 if control=="on" || control=="off" {toggle(329,y,control=="on")}
 else if !control.isEmpty {symbol(control,343,y,control=="eye" ? 16:12,muted)}
}
func settingTitle(_ title:String,_ y:CGFloat,_ icon:String){
 symbol(icon,36,y,17,accent)
 label(title,56,y,17,graphite,"bold")
}
func settingsHome(_ ready:Bool=true){
 secondary("设置")
 art(marks[1],164,153,62)
 word("thyme",195,237,30)
 let options=[("slider.horizontal.3","模型与云电脑",ready ? "已配置":"未设置"),
 ("link","连接器",""),("sun.horizon","外观","春 · 晨露")]
 let pane=rect(18,306,354,198,23)
 ink(pane,col("FFFFFF",0.70))
 outline(pane,col("FFFFFF",0.92),1)
 for (i,row) in options.enumerated(){
 let y=339+CGFloat(i)*66
 symbol(row.0,48,y,19,accent)
 label(row.1,78,y,17,graphite,"medium")
 label(row.2,320,y,14.5,muted,"",1)
 symbol("chevron.right",345,y,12,muted)
 if i<2{rule(y+33,78,352)}
 }
 type("thyme   0.1",195,775,13,muted,"AvenirNext-Medium")
}
func setup(_ mode:Int=0){
 let empty=mode==1, editing=mode==2
 secondary("模型与云电脑")
 type("保存",345,87,16,empty ? col("AEB4A7"):accent,"medium")
 settingTitle("模型",149,"circle.hexagongrid")
 lineGroup(174,[55,55])
 formRow(202,"当前模型","DeepSeek Flash","chevron.right")
 formRow(257,"API Key",empty ? "填写模型密钥":"••••••••••••••••",empty ? "":"eye")
 settingTitle("云电脑",335,"cloud")
 label("阿里云 FC",357,335,14,muted,"",1)
 lineGroup(361,[55,55,55])
 formRow(389,"地域","杭州","chevron.up.chevron.down")
 formRow(444,"API Key",empty ? "填写沙箱密钥":"••••••••••••••••",empty ? "":"eye")
 formRow(499,"桌面模板",empty || editing ? "首次使用时填写":"my-desktop")
 label(empty || editing ? "填好两项密钥即可聊天。":"沙箱按需启动，桌面空闲 1 分钟后自动释放。",25,551,14,muted)
 if empty || editing {
 label("第一次操作云电脑时，再填写桌面模板。",25,575,14,muted)
 }
 symbol("lock",76,751,13,muted)
 label("密钥保存在这台设备的钥匙串中。",93,751,14,muted)
 type("保存时不会启动沙箱。",195,781,13,muted)
}
func provider(_ custom:Bool=false){
 secondary("选择模型")
 if custom {type("完成",345,87,16,accent,"medium")}
 lineGroup(147,[59,59,59,59])
 for (i,title) in ["DeepSeek Flash","OpenAI","Anthropic","自定义"].enumerated(){
 let y=177+CGFloat(i)*59
 label(title,37,y,16,graphite,"medium")
 if i==(custom ? 3:0){symbol("checkmark",341,y,17,accent,.semibold)}
 else if i != 0{symbol("chevron.right",343,y,12,muted)}
 }
 if custom{
 lineGroup(420,[59,59,59])
 formRow(450,"服务地址","https://api.example.com/v1")
 formRow(509,"模型名称","my-model")
 formRow(568,"接口协议","Chat Completions","chevron.up.chevron.down")
 label("返回设置后，填写此服务的 API Key。",27,628,14,muted)
 }else{
 label("选好模型后，回到设置填写对应的 API Key。",27,419,14,muted)
 }
}
func connectors(_ state:Int=0){
 secondary("连接器")
 let connected=state==2 || state==3
 let services=[("钉钉","查看日程和待办","calendar","28649C","D9EBFC"),
 ("长桥","查看行情、自选股和持仓","chart.xyaxis.line","316A5A","DCEEE4"),
 ("Gmail","搜索邮件、整理摘要","envelope","A7483C","F8E6E0"),
 ("阿里云 CLI","查询云资源和运行状态","cloud","AA5C21","F9EAD8"),
 ("GitHub","查看仓库、Issue 和 PR","chevron.left.forwardslash.chevron.right","353B47","E6E8EB"),
 ("小宇宙","整理公开播客链接","headphones","415EA4","E0E9FA")]
 for (i,s) in services.enumerated(){
 let y=167+CGFloat(i)*88
 ink(rect(24,y-23,46,46,14),col(s.4))
 symbol(s.2,47,y,20,col(s.3))
 label(s.0,85,y-12,16.5,graphite,"medium")
 label(s.1,85,y+14,13.5,muted)
 if i<services.count-1{rule(y+44,85,365)}
 if i==5{
 label("添加链接",363,y,14,accent,"medium",1)
 }else if i==1 && connected{
 label("已授权",340,y,14,accent,"medium",1)
 symbol("chevron.right",358,y,12,muted)
 }else{
 ink(rect(293,y-17,72,34,17),col("43654C",0.095))
 type("连接",329,y,15,accent,"medium")
 }
 }
 if state==1 || state==3 || state==4{
 let service=services[state==1 ? 1:state==3 ? 4:5]
 ink(rect(0,0,W,H),col("1D251B",0.25))
 ink(rect(0,467,W,440,34),col("FAFBF6"))
 ink(rect(173,477,44,5,3),col("C8CDC5"))
 dot(351,509,14,col("E4E7E0"));symbol("xmark",351,509,12,graphite,.semibold)
 ink(rect(166,504,58,58,17),col(service.4));symbol(service.2,195,533,25,col(service.3))
 if state==4{
 type("添加小宇宙链接",195,597,21,graphite,"bold")
 ink(rect(22,636,346,52,16),col("EAEDE6"))
 label("粘贴公开节目或单集链接",37,662,15,muted)
 action("添加到对话",753)
 }else{
 type("连接"+service.0,195,597,22,graphite,"bold")
 type(state==1 ? "thyme 只查看行情、自选股和持仓。":"仅查看所选仓库的 Issue 和 PR。",195,644,15,graphite)
 type(state==1 ? "不下单、不修改订单，可随时断开。":"你可以在 GitHub 选择允许访问的仓库。",195,673,14,muted)
 action(state==1 ? "前往长桥授权":"前往 GitHub 授权",753)
 }
 }
}
func appearance(){
 secondary("外观")
 label("四季主题",26,152,19,graphite,"bold")
 for (i,s) in ["春","夏","秋","冬"].enumerated(){
 let x=19+CGFloat(i)*91
 place(x,188){
 let p=rect(0,0,79,145,20)
 place(0,0){
 p.addClip()
 place(0,-12,79/390.0){environment(i)}
 art(marks[1],21.5,53,36)
 }
 outline(p,col("FFFFFF",0.88),1.1)
 if i==0{
 outline(rect(-3,-3,85,151,23),accent,1.75)
 dot(61,18,9,accent);symbol("checkmark",61,18,10,.white,.bold)
 }
 type(s,39.5,362-188,15,i==0 ? accent:graphite,"medium")
 }
 }
 lineGroup(402,[59])
 formRow(432,"跟随季节切换","","off")
 label("App 图标",26,528,19,graphite,"bold")
 place(23,564){rect(0,0,64,64,15).addClip();art(icons[1],0,0,64)}
 outline(rect(23,564,64,64,15),col("344C26",0.1),0.8)
 label("展叶",105,584,17,graphite,"medium")
 label("跟随生长",105,611,14,muted)
 symbol("chevron.right",349,596,13,muted)
 label("随植株自动变化，长到「繁茂」后可自由选择。",26,664,14,muted)
}
func appIcon(_ stage:Int,_ x:CGFloat,_ y:CGFloat,_ size:CGFloat){
 let r=size*0.23
 let shape=rect(x,y,size,size,r)
 shadow(1.4,4,0.07){ink(shape,col(ivory))}
 place(0,0){shape.addClip();art(icons[stage],x,y,size)}
 outline(shape,col("344C26",0.10),0.9)
}
func iconPicker(_ unlocked:Bool=false){
 secondary("App 图标")
 let current=unlocked ? 3:1
 appIcon(current,137,141,116)
 type(unlocked ? "繁茂":"展叶",195,292,22,graphite,"bold")
 type(unlocked ? "全部图标已解锁":"图标随植株自动变化",195,330,15,accent,"medium")
 let names=["萌芽","展叶","分枝","繁茂"]
 if !unlocked{
 for i in 0...3{
 let y=412+CGFloat(i)*80
 let c=i==1 ? accent:muted
 if i != 3 {ink(rect(42.25,y+9,1.5,62),col("536D4E",0.2))}
 dot(43,y,4,i<=1 ? accent:col("BFC8B8"))
 if i==1{outline(rect(35,y-8,16,16,8),accent,1)}
 appIcon(i,70,y-26,52)
 label(names[i],144,y,17,graphite,i==1 ? "bold":"")
 label(["第 1 天","当前阶段","尚未到达","尚未到达"][i],355,y,14,c,"",1)
 }
 type("长到「繁茂」后，可自由选择任一阶段的图标。",195,757,14,muted)
 }else{
 for (i,title) in names.enumerated(){
 let x=CGFloat(i)*90+26
 appIcon(i,x,422,68)
 if i==current {
 outline(rect(x-3,419,74,74,19),accent,1.8)
 dot(x+59,432,10,accent)
 symbol("checkmark",x+59,432,10,.white,.bold)
 }
 type(title,x+34,519,15,i==current ? accent:graphite,"medium")
 }
 type("选择喜欢的图标，不会改变植株的成长状态。",195,606,14,muted)
 }
}
let pages:[(String,()->Void)] = [
 ("home",{home(0)}),("chat",{chat()}),("hold",{chat(true)}),("cloud",computer),("spring",{plant(0)}),("review",{plant(1)}),("water",{plant(2)}),("branch",{plant(3)}),("history",history),("memories",{plant(4)}),("library",{plant(5)}),("detail",detail),("attach",attach),("resources",resources),("draft",draft),("summer",{plant(0,1)}),("autumn",{plant(0,2)}),("winter",{plant(0,3)}),
 ("settings",{settingsHome()}),("first",{settingsHome(false)}),("configured",{setup()}),("empty",{setup(1)}),("editing",{setup(2)}),("models",{provider()}),("custom",{provider(true)}),("connectors",{connectors()}),("auth",{connectors(1)}),("linked",{connectors(2)}),("github",{connectors(3)}),("podcast",{connectors(4)}),("appearance",appearance),("icons",{iconPicker()}),("unlocked",{iconPicker(true)})]
func renderPages() throws{
 for (id,draw) in pages{
 if CommandLine.arguments.contains("--connectors") && !["connectors","auth","linked","github","podcast"].contains(id){continue}
 if CommandLine.arguments.contains("--settings") && !["first","settings","empty","editing","configured"].contains(id){continue}
 try autoreleasepool {
 let b=begin(W*3,H*3)
 place(0,0,3){draw();chrome()}
 try end(b,"screens/"+id)
 }
 }
}
func picture(_ id:String,_ x:CGFloat,_ y:CGFloat){
 let img=NSImage(contentsOf:root.appendingPathComponent("screens/"+id+".png"))!
 let path=rect(x,y,W,H,51)
 shadow(2.4,5.3,0.14){ink(path,.white)}
 place(0,0){
 path.addClip()
 place(x,y+H){
 var t=AffineTransform();t.scale(x:1,y:-1);(t as NSAffineTransform).concat()
 img.draw(in:.init(x:0,y:0,width:W,height:H))
 }
 }
 outline(path,col("455044",0.15),0.9)
}
let boards:[(String,String,[(String,String)])]=[
 ("01-tabs","日常", [("chat","对话"),("spring","记忆"),("cloud","云电脑")]),
 ("02-library","记忆", [("spring","记忆首页"),("memories","上滑翻看已保存的记忆"),("detail","回到原对话和相关文件")]),
 ("03-messages","消息", [("home","第一次打开"),("chat","按时间分段"),("hold","长按一条消息")]),
 ("04-memories","浇灌", [("spring","轻触「写作」"),("review","确认或修改"),("water","浇灌后，记忆融入植株"),("memories","回看记忆")]),
 ("05-growth","生长",[("water","第 38 天    展叶"),("branch","第 52 天    分枝"),("history","生长记录")]),
 ("06-seasons","四季",[("spring","春   ·   晨露"),("summer","夏   ·   林荫"),("autumn","秋   ·   斜阳"),("winter","冬   ·   薄霜")]),
 ("07-files","文件",[("memories","默认展示记忆"),("library","在同一页切换到文件"),("draft","把文件带回对话")]),
 ("08-attach","附件",[("attach","轻触输入框旁的「＋」"),("resources","选取已有文件"),("draft","随消息一起发送")]),
 ("09-settings","设置",[("first","设置首页"),("editing","模型与云电脑 · 同页配置"),("settings","保存后返回设置")]),
 ("10-connectors","连接器",[("connectors","连接器列表"),("auth","确认授权范围"),("linked","授权后回到列表")]),
 ("11-icons","外观",[("appearance","四季主题"),("icons","成长中 · 仅预览"),("unlocked","全部解锁 · 自由选择")]),
 ("12-model","模型",[("configured","点开当前模型"),("models","选择服务商或模型"),("custom","自定义时再填接口信息")]),
 ("13-services","连接器",[("linked","六个连接器"),("github","GitHub · 选择仓库授权"),("podcast","小宇宙 · 添加公开链接")])]
func renderBoards() throws{
 var page=CGRect(x:0,y:0,width:1350,height:1000)
 let pdf=CGContext(root.appendingPathComponent("thyme.pdf") as CFURL,mediaBox:&page,nil)!
 for (i,board) in boards.enumerated(){
 try autoreleasepool{
 let width=CGFloat(board.2.count)*426+60
 let height:CGFloat=i==4 ? 1168:1010
 let b=begin(width,height)
 ink(rect(0,0,width,height),col("EDEEE9"))
 art(marks[1],49,30,30)
 word("thyme",130,42,30)
 type(board.1,width-99,45,20,graphite,"medium",1,1)
 type(String(format:"%02d",i+1),width-50,45,19,muted,"AvenirNext-Medium",1,1)
 for (j,pair) in board.2.enumerated(){
 let x=48+CGFloat(j)*426
 picture(pair.0,x,86)
 type(pair.1,x+195,968,19,graphite,"medium",0.4)
 }
 if i==4 {
 rule(1005,48,width-48)
 for (j,title) in ["萌芽","展叶","分枝","繁茂"].enumerated(){
 let x=128+CGFloat(j)*309
 shadow(1.5,3,0.08){ink(rect(x,1042,88,88,21),col(ivory))}
 place(x,1042){rect(0,0,88,88,21).addClip();art(icons[j],0,0,88)}
 label(title,x+112,1086,20,graphite,"medium")
 }
 }
 try end(b,board.0)
 var box=CGRect(x:0,y:0,width:width,height:height)
 pdf.beginPage(mediaBox:&box)
 pdf.draw(b.cgImage(forProposedRect:nil,context:nil,hints:nil)!,in:box)
 pdf.endPage()
 }
 }
 pdf.closePDF()
}
if !CommandLine.arguments.contains("--boards"){try renderPages()}
try renderBoards()
