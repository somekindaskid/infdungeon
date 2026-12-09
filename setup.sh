#!/usr/bin/env bash
set -euo pipefail
GAME_DIR="${1:-$HOME/infinite-dungeon}"
if ! command -v cargo >/dev/null || ! command -v cc >/dev/null; then
  if command -v pacman >/dev/null; then
    echo 'Installing Rust and build dependencies (requires sudo).'
    sudo pacman -S --needed rust base-devel pkgconf libx11 libxi libglvnd alsa-lib
  else
    echo 'Install Rust (cargo), a C compiler and X11/OpenGL development libraries, then rerun.' >&2; exit 1
  fi
elif command -v pacman >/dev/null; then
  sudo pacman -S --needed pkgconf libx11 libxi libglvnd alsa-lib
fi
mkdir -p "$GAME_DIR/src"
cd "$GAME_DIR"
if [[ -f src/main.rs ]]; then
  cp src/main.rs "src/main.rs.bak.$(date +%s)"
fi
cat > Cargo.toml <<'EOF'
[package]
name = "infinite-dungeon"
version = "0.1.0"
edition = "2021"
[dependencies]
macroquad = "=0.4.16"
serde = { version = "1", features = ["derive"] }
serde_json = "1"
[profile.release]
opt-level = 3
lto = "thin"
EOF
cat > src/main.rs <<'RUST'
use macroquad::prelude::*;
use serde::{Deserialize, Serialize};
use std::{fs, path::PathBuf};
const W: f32 = 1100.; const H: f32 = 720.;
const LEFT: f32 = 38.; const RIGHT: f32 = 800.; const TOP: f32 = 112.; const BOTTOM: f32 = 650.;
const INK: Color = Color::new(0.10,0.12,0.20,1.); const PANEL: Color = Color::new(0.16,0.19,0.28,1.);
const CREAM: Color = Color::new(0.97,0.94,0.84,1.); const MINT: Color = Color::new(0.43,0.91,0.74,1.);
const GOLD: Color = Color::new(1.,0.77,0.36,1.);
const RARITIES: [&str;4] = ["Common", "Rare", "Epic", "Legendary"];
const MATERIALS: [&str;3] = ["Copper", "Moonstone", "Starsteel"];
fn rc(r: usize)->Color { [LIGHTGRAY, SKYBLUE, VIOLET, GOLD][r] }
#[derive(Clone,Copy,Serialize,Deserialize,PartialEq,Debug)] enum Kind { Blade, Blaster }
impl Kind { fn name(self)-> &'static str { match self { Self::Blade=>"Blade", Self::Blaster=>"Blaster" } } }
#[derive(Clone,Serialize,Deserialize)] struct Gear { kind:Kind, material:usize, rarity:usize, wear:i32, max:i32, power:f32 }
impl Gear {
    fn new(kind:Kind, material:usize, rarity:usize)->Self { let max=24+material as i32*10+rarity as i32*8; Self{kind,material,rarity,wear:max,max,power: 13.+material as f32*4.+rarity as f32*6.} }
    fn name(&self)->String { format!("{} {}",MATERIALS[self.material],self.kind.name()) }
    fn cost(&self)->i32 { 26+self.material as i32*12+self.rarity as i32*22 }
    fn slot(&self)->usize { self.material*4+self.rarity }
}
#[derive(Clone,Serialize,Deserialize)] struct Mob { x:f32,y:f32,hp:f32,max:f32,kind:u8, phase:f32 }
#[derive(Clone,Serialize,Deserialize)] struct Block {x:f32,y:f32,w:f32,h:f32}
#[derive(Clone,Serialize,Deserialize)] struct Quest {kind:u8, progress:i32, goal:i32, reward:i32}
impl Quest {fn name(&self)->&str {match self.kind{0=>"Pop slimes",1=>"Collect coins",_=>"Clear rooms"}}}
#[derive(Clone,Serialize,Deserialize)]
#[serde(default)]
struct Mods { damage:f32, speed:f32, player:f32, power:f32, coins:f32 }
impl Default for Mods { fn default()->Self {Self{damage:1.,speed:1.,player:1.,power:1.,coins:1.}} }
impl Mods {
 fn values(&self)->[f32;5]{[self.damage,self.speed,self.player,self.power,self.coins]}
 fn change(&mut self,i:usize,d:f32){let (v,min,max)=match i{0=>(&mut self.damage,0.,5.),1=>(&mut self.speed,0.,4.),2=>(&mut self.player,0.25,3.),3=>(&mut self.power,0.25,5.),_=>(&mut self.coins,0.,5.)};*v=(*v+d).clamp(min,max);}
}
#[derive(Clone,Serialize,Deserialize)] struct Game {
 #[serde(default)] mods:Mods,
    rng:u64, floor:u32, room:u32, x:f32,y:f32, hp:f32,max_hp:f32, coins:i32, ammo:i32, level:u32,xp:i32,
    gear:[Gear;2], active:usize, parts:[i32;12], mobs:Vec<Mob>, blocks:Vec<Block>, shop:bool,
    stock:[Gear;2], quest:Quest, cleared:bool, theme:usize, loot:Option<Gear>,
}
fn rand(r:&mut u64)->u32 { *r ^= *r<<13; *r ^= *r>>7; *r ^= *r<<17; (*r>>16) as u32 }
fn range(r:&mut u64,n:u32)->u32 {rand(r)%n.max(1)}
fn roll(r:&mut u64)->Gear {let p=range(r,100);let rarity=if p<3{3}else if p<13{2}else if p<39{1}else{0}; let material=range(r,3) as usize; let kind=if range(r,2)==0{Kind::Blade}else{Kind::Blaster};Gear::new(kind,material,rarity)}
fn quest(r:&mut u64, floor:u32)->Quest { let kind=range(r,3) as u8; let goal=match kind {0=>8+(floor.min(50) as i32),1=>50+floor.min(50) as i32*3,_=>3}; Quest{kind,progress:0,goal,reward:35+floor.min(100) as i32*5} }
impl Game {
 fn new()->Self {let mut r=std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).unwrap_or_default().as_nanos() as u64 |1; let q=quest(&mut r,1); let mut g=Self{mods:Mods::default(),rng:r,floor:1,room:1,x:LEFT+55.,y:(TOP+BOTTOM)/2.,hp:100.,max_hp:100.,coins:25,ammo:30,level:1,xp:0,gear:[Gear::new(Kind::Blade,0,0),Gear::new(Kind::Blaster,0,0)],active:0,parts:[0;12],mobs:vec![],blocks:vec![],shop:false,stock:[Gear::new(Kind::Blade,0,0),Gear::new(Kind::Blaster,0,0)],quest:q,cleared:false,theme:0,loot:None};g.parts[0]=2;g.generate();g}
 fn generate(&mut self){ self.x=LEFT+55.;self.y=(TOP+BOTTOM)/2.;self.cleared=false;self.loot=None;self.theme=range(&mut self.rng,4) as usize;self.blocks.clear();self.mobs.clear();self.shop=self.room%4==0;
  if self.shop {self.stock=[roll(&mut self.rng),roll(&mut self.rng)];self.stock[0].kind=Kind::Blade;self.stock[1].kind=Kind::Blaster; self.cleared=true;return;}
  // Randomized pillars on separated cells leave connected paths to the exit.
  for i in 0..6 {if range(&mut self.rng,3)!=0{let x=235.+(i%3) as f32*165.+range(&mut self.rng,35) as f32;let y=175.+(i/3) as f32*300.+range(&mut self.rng,40) as f32;self.blocks.push(Block{x,y,w:48.+range(&mut self.rng,25) as f32,h:48.});}}
  let boss=self.room%4==3;let count=if boss {4+(self.floor.min(10))}else{3+self.floor.min(10)+range(&mut self.rng,3)};
  for i in 0..count{let kind=if boss&&i==0{2}else{range(&mut self.rng,2) as u8};let max=(if kind==2{105.}else if kind==1{32.}else{22.})+self.floor.min(1000) as f32*4.;self.mobs.push(Mob{x:530.+range(&mut self.rng,210) as f32,y:TOP+40.+range(&mut self.rng,440) as f32,hp:max,max,kind,phase:range(&mut self.rng,100) as f32});}
 }
 fn add_coins(&mut self,n:i32){let n=(n as f32*self.mods.coins).round() as i32;self.coins=self.coins.saturating_add(n);if self.quest.kind==1{self.quest.progress=self.quest.progress.saturating_add(n);}}
 fn gain(&mut self,n:i32){self.xp+=n;while self.xp>=self.level.min(10000) as i32*30{self.xp-=self.level.min(10000) as i32*30;self.level+=1;self.max_hp+=8.;self.hp=(self.hp+20.).min(self.max_hp);}}
 fn next(&mut self){if self.room%4==0{self.floor+=1;}self.room+=1;self.generate();}
 fn repair(&mut self)->String {let w=&mut self.gear[self.active];let s=w.slot();if w.wear==w.max{return "Already at full durability".into();}if self.parts[s]==0{return format!("Need {} {} shard",RARITIES[w.rarity],MATERIALS[w.material]);}self.parts[s]-=1;w.wear=(w.wear+12).min(w.max);"Restored 12 durability".into()}
 fn equip(&mut self,g:Gear){let i=if g.kind==Kind::Blade{0}else{1};let old=&self.gear[i];self.parts[old.slot()]+=1;self.gear[i]=g;self.active=i;}
}
fn save_path()->PathBuf {let base=std::env::var_os("XDG_DATA_HOME").map(PathBuf::from).or_else(||std::env::var_os("HOME").map(|x|PathBuf::from(x).join(".local/share"))).unwrap_or_else(||PathBuf::from("."));base.join("infinite-dungeon/save.json")}
fn save(g:&Game)->Result<(),String>{let p=save_path();let parent=p.parent().ok_or("Missing save directory")?;fs::create_dir_all(parent).map_err(|e|e.to_string())?;let bytes=serde_json::to_vec_pretty(g).map_err(|e|e.to_string())?;let temp=p.with_extension("tmp");fs::write(&temp,bytes).map_err(|e|e.to_string())?;fs::rename(temp,p).map_err(|e|e.to_string())}
fn valid_gear(g:&Gear)->bool{g.material<3&&g.rarity<4&&g.max>0&&g.wear>=0&&g.wear<=g.max&&g.power.is_finite()}
fn load()->Result<Game,String>{let b=fs::read(save_path()).map_err(|e|e.to_string())?;let g:Game=serde_json::from_slice(&b).map_err(|e|e.to_string())?;if g.active>1||g.theme>3||g.rng==0||g.floor==0||g.room==0||g.level==0||!g.gear.iter().chain(g.stock.iter()).chain(g.loot.iter()).all(valid_gear){return Err("Invalid save".into());}Ok(g)}
fn save_msg(g:&Game)->String{match save(g){Ok(())=>"Saved to disk".into(),Err(e)=>format!("Save failed: {e}")}}
fn conf()->Conf{let mut c=Conf{window_title:"Infinite Dungeon | Hollow & Co.".into(),window_width:W as i32,window_height:H as i32,window_resizable:true,sample_count:4,..Default::default()};c.platform.swap_interval=Some(0);c}
fn txt(s:&str,x:f32,y:f32,size:f32,c:Color){draw_text(s,x,y,size,c);}
fn bar(x:f32,y:f32,w:f32,h:f32,v:f32,c:Color){draw_rectangle(x,y,w,h,INK);draw_rectangle(x+2.,y+2.,(w-4.)*v.clamp(0.,1.),h-4.,c);}
fn card(x:f32,y:f32,w:f32,h:f32,c:Color){draw_rectangle(x+3.,y+5.,w,h,INK);draw_rectangle(x,y,w,h,c);draw_rectangle_lines(x,y,w,h,2.,INK);}
fn body(x:f32,y:f32,r:f32,c:Color,eye:Color){draw_ellipse(x,y+r*0.8,r*1.1,r*0.35,0.,Color::new(0.,0.,0.,0.22));draw_circle(x,y,r+3.,INK);draw_circle(x,y,r,c);draw_circle(x-r*0.28,y-r*0.20,r*0.15,eye);draw_circle(x+r*0.28,y-r*0.20,r*0.15,eye);draw_circle(x-r*0.44,y-r*0.56,r*0.16,Color::new(1.,1.,1.,0.30));}
fn fit_camera()->Camera2D{
 let sw=screen_width().max(1.);let sh=screen_height().max(1.);let scale=(sw/W).min(sh/H);
 let vw=(W*scale).round().max(1.) as i32;let vh=(H*scale).round().max(1.) as i32;
 let mut c=Camera2D::from_display_rect(Rect::new(0.,0.,W,H));
 // Direct-to-screen cameras invert Y internally; keep logical Y increasing downward.
 c.zoom.y=2.0/H;
 c.viewport=Some((((sw-vw as f32)*0.5).round() as i32,((sh-vh as f32)*0.5).round() as i32,vw,vh));c
}
fn enemy_art(m:&Mob,p:Vec2,t:f32){
 let r=if m.kind==2{30.}else if m.kind==1{16.}else{18.};
 let phase=t*(if m.kind==1{8.}else{4.})+m.phase;
 let x=m.x;let y=m.y-phase.sin().abs()*r*0.25;let rx=r*(1.+phase.cos()*0.13);let ry=r*(0.9-phase.cos()*0.13);
 let c=if m.kind==2{Color::new(0.65,0.36,0.86,1.)}else if m.kind==1{Color::new(1.,0.53,0.27,1.)}else{Color::new(0.27,0.79,0.56,1.)};
 draw_ellipse(x,m.y+r*0.75,r*1.1,r*0.3,0.,Color::new(0.,0.,0.,0.25));
 if m.kind==1{for side in [-1.,1.]{draw_triangle(vec2(x+side*rx*0.4,y-ry*0.5),vec2(x+side*rx*1.7,y-ry),vec2(x+side*rx*1.3,y+ry*0.5),INK);draw_triangle(vec2(x+side*rx*0.6,y-ry*0.4),vec2(x+side*rx*1.4,y-ry*0.72),vec2(x+side*rx*1.1,y+ry*0.3),c);}}
 draw_ellipse(x,y,rx+3.,ry+3.,0.,INK);draw_ellipse(x,y,rx,ry,0.,c);
 draw_ellipse(x-rx*0.28,y-ry*0.55,rx*0.38,ry*0.17,-15.,Color::new(1.,1.,1.,0.33));
 draw_ellipse(x,y+ry*0.65,rx*0.7,ry*0.16,0.,Color::new(0.,0.,0.,0.12));
 if m.kind==2{let cy=y-ry*0.8;draw_rectangle(x-r*0.65,cy-r*0.32,r*1.3,r*0.35,INK);draw_rectangle(x-r*0.58,cy-r*0.29,r*1.16,r*0.26,GOLD);for i in -1..=1{let cx=x+i as f32*r*0.44;draw_triangle(vec2(cx-r*0.25,cy-r*0.26),vec2(cx,cy-r*0.88),vec2(cx+r*0.25,cy-r*0.26),INK);draw_triangle(vec2(cx-r*0.17,cy-r*0.28),vec2(cx,cy-r*0.68),vec2(cx+r*0.17,cy-r*0.28),GOLD);}draw_circle(x,cy-r*0.18,3.,SKYBLUE);}
 let look=(p-vec2(x,y)).normalize_or_zero();let blink=(t+m.phase*0.11).rem_euclid(4.1)>3.96;
 for side in [-1.,1.]{let ex=x+side*rx*0.32;let ey=y-ry*0.08;if blink{draw_line(ex-r*0.16,ey,ex+r*0.16,ey,2.5,INK);}else{draw_ellipse(ex,ey,r*0.22,r*0.27,0.,CREAM);draw_circle(ex+look.x*r*0.08,ey+look.y*r*0.08,r*0.12,INK);draw_circle(ex+look.x*r*0.08-r*0.04,ey+look.y*r*0.08-r*0.04,r*0.04,WHITE);}if m.kind==1{draw_line(ex-side*r*0.18,ey-r*0.25,ex+side*r*0.19,ey-r*0.38,3.,INK);}}
 if m.kind==2{draw_ellipse(x,y+r*0.35,r*0.16,r*0.11,0.,INK);}else{draw_line(x-r*0.15,y+r*0.23,x,y+r*0.30,2.,INK);draw_line(x,y+r*0.30,x+r*0.15,y+r*0.23,2.,INK);}
 if m.hp<m.max||m.kind==2{bar(x-r,m.y+r*1.18,r*2.,6.,m.hp/m.max,c);}
}
fn hero_art(p:Vec2,aim:Vec2,moving:bool,kind:Kind,rarity:usize,inv:f32,t:f32){
 let x=p.x;let y=p.y+if moving{(t*15.).sin()*2.5}else{(t*3.).sin()*1.2};
 let navy=Color::new(0.16,0.24,0.40,1.);let teal=Color::new(0.16,0.66,0.69,1.);let red=Color::new(0.76,0.24,0.40,1.);
 draw_ellipse(x,p.y+20.,23.,7.,0.,Color::new(0.,0.,0.,0.3));
 let side=if aim.x<0.{-1.}else{1.};let tail=vec2(x-side*(29.+(t*6.).sin()*4.),y+20.);
 draw_triangle(vec2(x-12.,y-7.),vec2(x+12.,y+10.),tail,INK);draw_triangle(vec2(x-9.,y-4.),vec2(x+7.,y+8.),tail+vec2(side*5.,-3.),red);
 for (i,dx) in [-8.,8.].iter().enumerate(){let foot=if moving{(t*15.+i as f32*3.14).sin()*3.}else{0.};draw_ellipse(x+*dx,y+18.+foot,7.,5.,0.,INK);}
 draw_ellipse(x,y+6.,17.,18.,0.,INK);draw_ellipse(x,y+5.,14.,14.,0.,navy);draw_rectangle(x-12.,y+10.,24.,5.,GOLD);draw_rectangle(x-3.,y+9.,6.,7.,CREAM);
 draw_circle(x,y-10.,21.,INK);draw_circle(x,y-10.,18.,teal);draw_ellipse(x+aim.x*3.,y-8.+aim.y*2.,13.,10.,0.,navy);
 for dx in [-5.,5.]{draw_ellipse(x+aim.x*4.+dx,y-9.+aim.y*2.,2.6,if t.rem_euclid(4.4)>4.26{1.}else{4.},0.,CREAM);}
 draw_line(x-9.,y-24.,x+3.,y-26.,3.,MINT);draw_rectangle(x-12.,y+2.,24.,5.,red);
 let hand=vec2(x,y+5.)+aim*17.;let tip=hand+aim*(if kind==Kind::Blade{22.}else{15.});
 draw_line(hand.x,hand.y,tip.x,tip.y,if kind==Kind::Blade{7.}else{11.},INK);draw_line(hand.x,hand.y,tip.x,tip.y,if kind==Kind::Blade{4.}else{7.},rc(rarity));draw_circle(hand.x,hand.y,5.,GOLD);
 if inv>0.&&((inv*12.) as i32)%2==0{draw_circle_lines(x,y,24.,3.,CREAM);}
}
fn collide(p:Vec2,blocks:&[Block])->bool{blocks.iter().any(|b|p.x>b.x-16.&&p.x<b.x+b.w+16.&&p.y>b.y-16.&&p.y<b.y+b.h+16.)}
struct Spark{p:Vec2,v:Vec2,t:f32,c:Color}
fn burst(s:&mut Vec<Spark>,p:Vec2,c:Color){for i in 0..10{let a=i as f32*0.628;s.push(Spark{p,v:vec2(a.cos(),a.sin())*105.,t:0.35,c});}}
#[macroquad::main(conf)]
async fn main(){
 let mut g=Game::new();let mut menu=true;let mut paused=false;let mut msg=String::from("Welcome, explorer!");let mut cooldown=0f32;let mut inv=0f32;let mut sparks:Vec<Spark>=vec![];let mut flash:Option<(Vec2,Vec2,f32,Kind)>=None;let mut inventory=false;let mut mods_open=false;let mut row=0usize;let mut fullscreen=false;let mut aim=vec2(1.,0.);let mut moving=false;
 loop {
  let start=std::time::Instant::now();let dt=get_frame_time().clamp(0.,0.05);moving=false;
  if is_key_pressed(KeyCode::F11){fullscreen=!fullscreen;set_fullscreen(fullscreen);}
  if menu {if is_key_pressed(KeyCode::N){g=Game::new();menu=false;msg=save_msg(&g);}if is_key_pressed(KeyCode::L){match load(){Ok(saved)=>{g=saved;menu=false;msg="Adventure restored".into();},Err(e)=>msg=format!("No usable save: {e}")}}}
  else {
   let was_mods=mods_open;
   if is_key_pressed(KeyCode::F1){mods_open=!mods_open;inventory=false;if !mods_open{msg=save_msg(&g);}}
   if mods_open{if is_key_pressed(KeyCode::Up){row=(row+4)%5;}if is_key_pressed(KeyCode::Down){row=(row+1)%5;}if is_key_pressed(KeyCode::Left){g.mods.change(row,-0.25);}if is_key_pressed(KeyCode::Right){g.mods.change(row,0.25);}if is_key_pressed(KeyCode::Backspace){g.mods=Mods::default();}if is_key_pressed(KeyCode::Escape){mods_open=false;msg=save_msg(&g);}}
   else if !was_mods{if is_key_pressed(KeyCode::Escape){paused=!paused;inventory=false;}if is_key_pressed(KeyCode::Tab){inventory=!inventory;}}
   if is_key_pressed(KeyCode::F5){msg=save_msg(&g);}if is_key_pressed(KeyCode::F9){match load(){Ok(saved)=>{g=saved;paused=false;inventory=false;mods_open=false;cooldown=0.;inv=0.;sparks.clear();flash=None;msg="Adventure restored".into();},Err(e)=>msg=format!("Load failed: {e}")}}
   if g.hp<=0.{if is_key_pressed(KeyCode::N){g=Game::new();msg=save_msg(&g);paused=false;inventory=false;}}
   else if !paused && !inventory && !mods_open && !was_mods {
    cooldown=(cooldown-dt).max(0.);inv=(inv-dt).max(0.);
    if is_key_pressed(KeyCode::Key1){g.active=0;}if is_key_pressed(KeyCode::Key2){g.active=1;}
    if is_key_pressed(KeyCode::R){msg=g.repair();}
    if is_key_pressed(KeyCode::Q){if g.quest.progress>=g.quest.goal{let reward=g.quest.reward;g.coins+=reward;g.gain(25);g.quest=quest(&mut g.rng,g.floor);msg=format!("Quest complete! +{reward} coins");}else{msg="Quest still in progress".into();}}
    if g.shop {
     if is_key_pressed(KeyCode::Key3){if g.coins>=12{g.coins-=12;g.ammo+=24;msg="Bought 24 energy cells".into();}else{msg="Need 12 coins".into();}}
     if is_key_pressed(KeyCode::Key4){if g.coins>=15{g.coins-=15;g.hp=(g.hp+40.).min(g.max_hp);msg="Restored 40 HP".into();}else{msg="Need 15 coins".into();}}
     for (i,key) in [KeyCode::Key5,KeyCode::Key6].iter().enumerate(){if is_key_pressed(*key){let item=g.stock[i].clone();let price=item.cost();if g.coins>=price{g.coins-=price;g.equip(item);g.stock[i]=roll(&mut g.rng);g.stock[i].kind=if i==0{Kind::Blade}else{Kind::Blaster};msg="New equipment! Old item recycled into a shard".into();}else{msg=format!("Need {price} coins");}}}
     if is_key_pressed(KeyCode::Key7){let cost=8+g.gear[g.active].rarity as i32*6+g.gear[g.active].material as i32*3;if g.coins>=cost{g.coins-=cost;let slot=g.gear[g.active].slot();g.parts[slot]+=1;msg="Bought a matching repair shard".into();}else{msg=format!("Need {cost} coins");}}
     if is_key_pressed(KeyCode::Key8){let w=&mut g.gear[g.active];let cost=18;if g.coins>=cost&&w.wear<w.max{g.coins-=cost;w.wear=(w.wear+12).min(w.max);msg="Merchant restored 12 durability".into();}else{msg="Need 18 coins and damaged gear".into();}}
    }else{
     let mut d=Vec2::ZERO;if is_key_down(KeyCode::W){d.y-=1.;}if is_key_down(KeyCode::S){d.y+=1.;}if is_key_down(KeyCode::A){d.x-=1.;}if is_key_down(KeyCode::D){d.x+=1.;}moving=d.length_squared()>0.;d=d.normalize_or_zero()*235.*g.mods.player*dt;
     let nx=(g.x+d.x).clamp(LEFT+20.,RIGHT-20.);let ny=(g.y+d.y).clamp(TOP+20.,BOTTOM-20.);if !collide(vec2(nx,g.y),&g.blocks){g.x=nx;}if !collide(vec2(g.x,ny),&g.blocks){g.y=ny;}
     let player=vec2(g.x,g.y);let mut arrow=Vec2::ZERO;if is_key_down(KeyCode::Up){arrow.y-=1.;}if is_key_down(KeyCode::Down){arrow.y+=1.;}if is_key_down(KeyCode::Left){arrow.x-=1.;}if is_key_down(KeyCode::Right){arrow.x+=1.;}let arrows=arrow.length_squared()>0.;if arrows{aim=arrow.normalize_or_zero();}
     if (arrows||is_key_down(KeyCode::Space))&&cooldown<=0.&&!g.cleared{
      let w=&mut g.gear[g.active];let kind=w.kind;let broken=w.wear==0;let mut power=w.power+g.level as f32*1.5;
      if broken{power=4.+g.level as f32*0.6;}power*=g.mods.power;let usable=kind==Kind::Blade||g.ammo>0;
      if usable{if kind==Kind::Blaster{g.ammo-=1;}if w.wear>0{w.wear-=1;}cooldown=if kind==Kind::Blade{0.32}else{0.23};let reach=if kind==Kind::Blade{85.}else{490.};let end=player+aim*reach;flash=Some((player,end,0.12,kind));
       if kind==Kind::Blade{for m in &mut g.mobs{let v=vec2(m.x,m.y)-player;if v.length()<reach+15.&&(v.length()<24.||v.normalize_or_zero().dot(aim)>0.20){m.hp-=power;burst(&mut sparks,vec2(m.x,m.y),MINT);}}}
       else{let target=g.mobs.iter().enumerate().filter_map(|(i,m)|{let v=vec2(m.x,m.y)-player;let along=v.dot(aim);let side=(v-aim*along).length();if along>0.&&along<reach&&side<if m.kind==2{35.}else{23.}{Some((i,along))}else{None}}).min_by(|a,b|a.1.total_cmp(&b.1));if let Some((i,_))=target{let m=&mut g.mobs[i];m.hp-=power;burst(&mut sparks,vec2(m.x,m.y),SKYBLUE);}}
      }else{cooldown=0.4;msg="Out of energy cells! Press 1 for blade".into();}
     }
     let mut popped=0;let mut earned=0;let mut hit=false;
     for m in &mut g.mobs{if m.hp<=0.{popped+=1;earned+=if m.kind==2{30}else{5};continue;}let pos=vec2(m.x,m.y);let v=(player-pos).normalize_or_zero();m.phase+=dt*(if m.kind==1{3.5}else{1.8});let pulse=m.phase.sin();let tangent=vec2(-v.y,v.x);
      let (speed,sway)=if m.kind==2{(48.+pulse.max(0.)*32.,0.10)}else if m.kind==1{(75.+pulse.max(0.)*75.,0.38)}else{(52.+pulse.max(0.)*40.,0.16)};
      let step=(v+tangent*pulse*sway).normalize_or_zero()*speed*g.mods.speed*dt;
      m.x=(m.x+step.x).clamp(LEFT+18.,RIGHT-18.);m.y=(m.y+step.y).clamp(TOP+18.,BOTTOM-18.);
      if vec2(m.x,m.y).distance(player)<(if m.kind==2{40.}else{29.})&&inv<=0.&&g.mods.damage>0.{hit=true;inv=0.8;g.hp=(g.hp-(if m.kind==2{17.}else{8.})*g.mods.damage).max(0.);}}
     if hit{burst(&mut sparks,player,ORANGE);}
     g.mobs.retain(|m|m.hp>0.);
     if popped>0{g.add_coins(earned);g.gain(popped*8);if g.quest.kind==0{g.quest.progress+=popped;}for _ in 0..popped{let slot=if range(&mut g.rng,100)<65{g.gear[g.active].slot()}else{range(&mut g.rng,12) as usize};if range(&mut g.rng,100)<45{g.parts[slot]+=1;}if range(&mut g.rng,3)==0{g.ammo+=3;}}}
     if g.mobs.is_empty()&&!g.cleared{g.cleared=true;g.add_coins(10);if g.quest.kind==2{g.quest.progress+=1;}if range(&mut g.rng,100)<48||g.room%4==3{g.loot=Some(roll(&mut g.rng));}msg=save_msg(&g);}
     if g.cleared&&is_key_pressed(KeyCode::E){if let Some(item)=g.loot.take(){let name=item.name();g.equip(item);msg=format!("Equipped {name}; previous gear recycled");}}
     if g.cleared&&is_key_pressed(KeyCode::X){if let Some(item)=g.loot.take(){let slot=item.slot();g.parts[slot]+=2;msg="Loot recycled into two matching shards".into();}}
    }
    if g.cleared&&is_key_pressed(KeyCode::Enter){g.next();cooldown=0.;inv=0.;sparks.clear();flash=None;msg=save_msg(&g);}
   }
  }
  if !paused&&!inventory&&!mods_open{for s in &mut sparks{s.p+=s.v*dt;s.t-=dt;}sparks.retain(|s|s.t>0.);if let Some((_,_,t,_))=&mut flash{*t-=dt;}if flash.as_ref().is_some_and(|x|x.2<=0.){flash=None;}}
  set_default_camera();clear_background(Color::new(0.055,0.065,0.09,1.));let cam=fit_camera();set_camera(&cam);draw_rectangle(0.,0.,W,H,INK);
  txt("HOLLOW & CO.",38.,44.,34.,CREAM);txt("INFINITE DUNGEON",39.,70.,17.,MINT);txt(&format!("FLOOR {:02}  /  ROOM {:02}",g.floor,(g.room-1)%4+1),390.,46.,26.,CREAM);txt(&format!("{} FPS",get_fps()),1000.,43.,19.,MINT);
  let palette=[Color::new(0.29,0.36,0.43,1.),Color::new(0.33,0.29,0.45,1.),Color::new(0.26,0.40,0.35,1.),Color::new(0.44,0.32,0.29,1.)];let floor=palette[g.theme];card(LEFT-8.,TOP-8.,RIGHT-LEFT+16.,BOTTOM-TOP+16.,PANEL);draw_rectangle(LEFT,TOP,RIGHT-LEFT,BOTTOM-TOP,floor);
  for i in 0..19{for j in 0..13{let x=LEFT+i as f32*40.;let y=TOP+j as f32*40.;draw_rectangle(x+1.,y+1.,38.,38.,Color::new(1.,1.,1.,if (i+j)%2==0{0.035}else{0.008}));}}
  if g.shop {txt("THE WANDERING MERCHANT",95.,169.,32.,CREAM);body(690.,190.,36.0,GOLD,INK);txt("Supplies and equipment",96.,200.,21.,MINT);
   for (i,(a,b)) in [("[3] Energy cells x24","12 coins".to_string()),("[4] Berry tonic +40 HP","15 coins".into()),("[5] New blade",format!("{} / {} / {}c",g.stock[0].name(),RARITIES[g.stock[0].rarity],g.stock[0].cost())),("[6] New blaster",format!("{} / {} / {}c",g.stock[1].name(),RARITIES[g.stock[1].rarity],g.stock[1].cost())),("[7] Matching repair shard",format!("{} coins",8+g.gear[g.active].rarity as i32*6+g.gear[g.active].material as i32*3)),("[8] Merchant repair +12","18 coins".into())].iter().enumerate(){let x=80.+(i%2) as f32*355.;let y=247.+(i/2) as f32*94.;card(x,y,337.,76.,PANEL);txt(a,x+12.,y+28.,22.,CREAM);txt(b,x+12.,y+53.,17.,GOLD);}
   txt("1/2 select gear  |  R use shard  |  Enter leave shop",87.,602.,22.,CREAM);
  }else{
   for b in &g.blocks{draw_rectangle(b.x+5.,b.y+9.,b.w,b.h,Color::new(0.,0.,0.,0.23));card(b.x,b.y,b.w,b.h,Color::new(0.48,0.51,0.62,1.));draw_rectangle(b.x+6.,b.y+6.,b.w-12.,10.,Color::new(0.75,0.78,0.85,1.));}
   let gate_y=(TOP+BOTTOM)/2.;card(RIGHT-16.,gate_y-46.,16.,92.,if g.cleared{MINT}else{INK});
   for m in &g.mobs{enemy_art(m,vec2(g.x,g.y),get_time() as f32);}
   if let Some((a,b,_,kind))=flash{if kind==Kind::Blaster{draw_line(a.x,a.y,b.x,b.y,6.,SKYBLUE);draw_line(a.x,a.y,b.x,b.y,2.,CREAM);}else{let dir=b-a;let angle=dir.y.atan2(dir.x);for i in 0..13{let u=angle-1.1+i as f32*2.2/13.;let v=angle-1.1+(i+1) as f32*2.2/13.;let p=a+vec2(u.cos(),u.sin())*64.;let q=a+vec2(v.cos(),v.sin())*64.;draw_line(p.x,p.y,q.x,q.y,5.,GOLD);}}}
   hero_art(vec2(g.x,g.y),aim,moving,g.gear[g.active].kind,g.gear[g.active].rarity,inv,get_time() as f32);
   for s in &sparks{draw_circle(s.p.x,s.p.y,3.,s.c);}
   if g.cleared{card(137.,519.,560.,110.,PANEL);txt("ROOM CLEARED  /  Enter to continue",153.,548.,26.,MINT);if let Some(w)=&g.loot{txt(&format!("Found: {} {}",RARITIES[w.rarity],w.name()),153.,576.,22.,rc(w.rarity));txt("E equip & recycle old   /   X salvage   /   Enter skip",153.,605.,19.,CREAM);}else{txt("The gate is open. Your adventure is saved.",153.,584.,21.,CREAM);}}
  }
  card(820.,96.,264.,562.,PANEL);txt(&format!("LVL {}",g.level),836.,124.,26.,GOLD);txt(&format!("{} / {} HP",g.hp.ceil() as i32,g.max_hp as i32),836.,152.,20.,CREAM);bar(836.,162.,230.,15.,g.hp/g.max_hp,MINT);bar(836.,183.,230.,7.,g.xp as f32/(g.level.min(10000)*30) as f32,SKYBLUE);txt(&format!("{} coins  /  {} cells",g.coins,g.ammo),836.,218.,22.,GOLD);
  for (i,w) in g.gear.iter().enumerate(){let y=238.+i as f32*93.;card(831.,y,242.,85.,if g.active==i{Color::new(0.26,0.31,0.40,1.)}else{INK});txt(&format!("[{}] {}",i+1,w.name()),841.,y+22.,20.,CREAM);txt(&format!("{}  |  {} / {}",RARITIES[w.rarity],w.wear,w.max),841.,y+44.,18.,rc(w.rarity));bar(841.,y+55.,218.,9.,w.wear as f32/w.max as f32,if w.wear<=5{ORANGE}else{MINT});txt(&format!("{} matching shards",g.parts[w.slot()]),841.,y+79.,15.,LIGHTGRAY);}
  txt("SIDE QUEST",836.,448.,20.,MINT);txt(g.quest.name(),836.,474.,23.,CREAM);txt(&format!("{} / {}  |  {}c reward",g.quest.progress.min(g.quest.goal),g.quest.goal,g.quest.reward),836.,500.,18.,GOLD);bar(836.,509.,230.,10.,g.quest.progress as f32/g.quest.goal.max(1) as f32,MINT);txt("Q claim  /  Tab inventory",836.,543.,19.,CREAM);txt("R repair selected gear",836.,570.,19.,CREAM);txt("F5 save  /  F9 load",836.,597.,19.,CREAM);txt("F1 mods / Esc pause",836.,624.,19.,CREAM);
  txt("WASD move  /  Arrows aim + use gear  /  Space repeat  /  F11 fullscreen",38.,686.,19.,CREAM);let short:String=msg.chars().take(78).collect();txt(&short,38.,709.,17.,GOLD);
  if inventory&&!menu{draw_rectangle(0.,0.,W,H,Color::new(0.,0.,0.,0.76));card(220.,120.,660.,470.,PANEL);txt("MATERIAL SATCHEL",250.,166.,34.,CREAM);txt("Matching material + rarity restores 12 durability.",250.,200.,22.,MINT);for m in 0..3{txt(MATERIALS[m],250.,254.+m as f32*87.,25.,GOLD);for r in 0..4{let x=250.+r as f32*150.;let y=271.+m as f32*87.;txt(RARITIES[r],x,y,18.,rc(r));txt(&format!("x{}",g.parts[m*4+r]),x,y+27.,24.,CREAM);}}txt("Tab to return",250.,554.,22.,CREAM);}
  if paused&&!menu{draw_rectangle(0.,0.,W,H,Color::new(0.,0.,0.,0.68));card(330.,260.,440.,180.,PANEL);txt("PAUSED",470.,312.,40.,CREAM);txt("Esc resume / F5 save / F9 load",365.,357.,24.,MINT);}
  if g.hp<=0.&&!menu{draw_rectangle(0.,0.,W,H,Color::new(0.,0.,0.,0.76));card(300.,235.,500.,220.,PANEL);txt("OUT OF STEAM!",398.,295.,38.,GOLD);txt("N new adventure / F9 reload last save",329.,355.,23.,CREAM);}
  if menu{draw_rectangle(0.,0.,W,H,INK);for i in 0..8{let x=80.+i as f32*135.;body(x,570.+(get_time() as f32*2.+i as f32).sin()*12.,25.,[MINT,SKYBLUE,VIOLET,GOLD][i%4],INK);}txt("HOLLOW & CO.",285.,220.,66.,CREAM);txt("I N F I N I T E   D U N G E O N",315.,266.,25.,MINT);txt("N  New adventure   /   L  Continue saved game",306.,364.,27.,GOLD);txt(&msg,250.,425.,19.,CREAM);}
  if mods_open&&!menu{
   draw_rectangle(0.,0.,W,H,Color::new(0.,0.,0.,0.76));card(235.,90.,630.,540.,PANEL);
   txt("DUNGEON MODIFIERS",270.,145.,38.,CREAM);txt("Tune your adventure. Changes are saved with this run.",270.,179.,20.,MINT);
   let labels=["Enemy damage","Enemy speed","Player speed","Equipment power","Coin drops"];let values=g.mods.values();
   for i in 0..5{let y=210.+i as f32*65.;card(265.,y,570.,56.,if i==row{Color::new(0.27,0.34,0.45,1.)}else{INK});txt(if i==row{">"}else{" "},280.,y+35.,24.,MINT);txt(labels[i],309.,y+35.,24.,CREAM);txt(&format!("<  {:.2}x  >",values[i]),650.,y+35.,24.,GOLD);}
   txt("Up/Down select   Left/Right adjust by 0.25x",270.,568.,21.,CREAM);txt("Backspace reset   /   F1 or Esc close and save",270.,600.,21.,MINT);
  }
  set_default_camera();
  // VSync off; pace the main loop toward 60 frames/second.
  let frame=std::time::Duration::from_secs_f64(1.0/60.0);if let Some(left)=frame.checked_sub(start.elapsed()){std::thread::sleep(left);}next_frame().await;
 }
}
RUST
cat > play.sh <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")"
exec ./target/release/infinite-dungeon "$@"
EOF
chmod +x play.sh
cargo build --release
printf '\nBuilt successfully. Run: %q/play.sh\n' "$GAME_DIR"
