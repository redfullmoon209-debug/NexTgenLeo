const { chromium } = require('playwright');
const { spawn } = require('child_process');
const { PNG } = require('pngjs');

const URL = 'http://127.0.0.1:8060';
async function diagnostics(page) {
  return page.evaluate(() => window.leoDiagnostics);
}
// Require visible pixels, not merely MeshInstance3D nodes. Prior CI
// accepted a completely blank PC portrait because the meshes existed.
async function inspectAvatarPixels(page, bounds) {
  const current = await diagnostics(page);
  const screenshot = PNG.sync.read(await page.screenshot());
  const sx = screenshot.width / current.viewport_size[0];
  const sy = screenshot.height / current.viewport_size[1];
  const x0 = Math.max(0, Math.floor((bounds[0] + 0.22*bounds[2])*sx));
  const x1 = Math.min(screenshot.width, Math.ceil((bounds[0] + 0.78*bounds[2])*sx));
  const y0 = Math.max(0, Math.floor((bounds[1] + 0.17*bounds[3])*sy));
  const y1 = Math.min(screenshot.height, Math.ceil((bounds[1] + 0.86*bounds[3])*sy));
  let skinPixels=0, colourPixels=0;
  for(let y=y0;y<y1;y++) for(let x=x0;x<x1;x++) {
    const i=(screenshot.width*y+x)*4;
    const [red,green,blue,alpha]=screenshot.data.slice(i,i+4);
    if(alpha<220)continue;
    if(red>96 && green>64 && blue>38 && red>green*1.09 && green>blue*1.06)skinPixels++;
    if((red>85 && green<red*.8 && blue>red*.7)||(blue>105 && blue>red*1.3 && blue>green*1.08))colourPixels++;
  }
  return {skinPixels,colourPixels,region:[x0,y0,x1,y1]};
}
async function clickGodot(page, point) {
  if (!point || point.length < 2) throw Error('Missing Godot control coordinates');
  const d = await diagnostics(page);
  await page.mouse.click(point[0] * d.screen_size[0] / d.viewport_size[0],
                         point[1] * d.screen_size[1] / d.viewport_size[1]);
}
async function selectCharacter(page,gender,job,touch=false) {
  await page.waitForFunction(()=>window.leoCharacterSelect?.enter,null,{timeout:60000});
  if(await page.evaluate(()=>!!window.leoDiagnostics)) throw Error('World started before character confirmation');
  async function press(key, id) {
    const d=await page.evaluate(()=>window.leoCharacterSelect);
    const point=id ? d[key][id] : d[key];
    const v=page.viewportSize();
    const x=point[0]*v.width/d.viewport[0],y=point[1]*v.height/d.viewport[1];
    if(touch) await page.touchscreen.tap(x,y);
    else await page.mouse.click(x,y);
  }
  if(!touch) {
    await page.waitForFunction(()=>window.leoLocale?.thai_font,null,{timeout:10000});
    const loc=await page.evaluate(()=>window.leoLocale);
    const v=page.viewportSize();
    await page.mouse.click(loc.button[0]*v.width/loc.viewport[0],loc.button[1]*v.height/loc.viewport[1]);
    await page.waitForFunction(()=>window.leoLocale.language==='en' && window.leoLocale.enter_label==='Enter Game',null,{timeout:10000});
    await page.mouse.click(loc.button[0]*v.width/loc.viewport[0],loc.button[1]*v.height/loc.viewport[1]);
    await page.waitForFunction(()=>window.leoLocale.language==='th' && window.leoLocale.enter_label==='เข้าเกม',null,{timeout:10000});
  }
  await press('gender_buttons',gender);
  await press('job_buttons',job);
  await page.waitForFunction(([g,j])=>window.leoCharacterSelect.gender===g&&window.leoCharacterSelect.job===j,[gender,job],{timeout:10000});
  if(!touch) {
    await press('lab');
    await page.waitForFunction(()=>window.leoSkillLab?.skill,null,{timeout:15000});
    const lab=await page.evaluate(()=>window.leoSkillLab);
    if(lab.job!==job || lab.skill.range!==3 || !lab.read_only || lab.skill_count!==14 || lab.editor_controls!==0) throw Error('Public skill guide is not read-only or missing catalog');
    await page.waitForFunction(()=>Object.keys(window.leoSkillLab.skill_buttons||{}).length===14 && window.leoSkillLab.skill_buttons['13'][1]>window.leoSkillLab.skill_buttons['0'][1]+20,null,{timeout:15000});
    async function clickSkillGuide(key,id) {
      let guide=await page.evaluate(()=>window.leoSkillLab);
      const v=page.viewportSize();
      const toScreen=(p)=>[p[0]*v.width/guide.viewport[0],p[1]*v.height/guide.viewport[1]];
      for(let attempt=0;attempt<8;attempt++){
        const point=guide[key][id],r=guide.scroll_rect;
        if(point[1]>=r[1]+2 && point[1]<=r[1]+r[3]-2) {
          await page.mouse.click(...toScreen(point));return;
        }
        await page.mouse.move(...toScreen([r[0]+r[2]/2,r[1]+r[3]/2]));
        await page.mouse.wheel(0,point[1]>r[1]+r[3]?250:-250);
        await page.waitForTimeout(350);
        guide=await page.evaluate(()=>window.leoSkillLab);
      }
      throw Error('Skill guide tile not reachable: '+JSON.stringify({key,id,guide}));
    }
    await clickSkillGuide('skill_buttons','13');
    await page.waitForFunction(()=>window.leoSkillLab.source===13,null,{timeout:10000});
    await clickSkillGuide('skill_buttons','0');
    await page.waitForFunction(()=>window.leoSkillLab.source===0,null,{timeout:10000});
    await clickSkillGuide('type_buttons','2');
    await page.waitForFunction(()=>window.leoSkillLab.mode===2&&window.leoSkillLab.catalog_key==='Red:2'&&window.leoSkillLab.catalog.length===14&&window.leoSkillLab.catalog.slice(0,7).every(s=>s.radius===0),null,{timeout:10000});
    await clickSkillGuide('type_buttons','1');
    await page.waitForFunction(()=>window.leoSkillLab.mode===1&&window.leoSkillLab.catalog_key==='Red:1'&&window.leoSkillLab.catalog.length===14&&window.leoSkillLab.catalog.slice(0,7).every(s=>s.radius>0),null,{timeout:10000});
    await page.screenshot({path:'build/leo-skill-lab.png'});
    const v=page.viewportSize();
    await page.mouse.click(lab.back[0]*v.width/lab.viewport[0],lab.back[1]*v.height/lab.viewport[1]);
  }
  await press('enter');
  await page.waitForFunction(([g,j])=>window.leoDiagnostics?.gender===g&&window.leoDiagnostics?.job===j,[gender,job],{timeout:60000});
}
async function openBag(page) {
  await page.keyboard.press('b');
  await page.waitForFunction(() => window.leoDiagnostics?.silver?.open === true, null, {timeout:15000});
}
async function closeBag(page) {
  await page.keyboard.press('Escape');
  await page.waitForFunction(() => window.leoDiagnostics?.silver?.open === false, null, {timeout:15000});
}
(async () => {
  const server = spawn('python', ['-m','http.server','8060','--bind','127.0.0.1','--directory','build/web']);
  let browser, currentPage;
  let completed = false;
  const errors = [];
  try {
    browser = await chromium.launch({headless:true,args:['--no-sandbox','--use-gl=angle','--use-angle=swiftshader','--enable-unsafe-swiftshader']});
    const context = await browser.newContext({viewport:{width:1280,height:720}});
    const page = await context.newPage();
    currentPage = page;
    page.on('pageerror', error => errors.push('Desktop: ' + error.message));
    page.on('console', m => {if (m.type() === 'error' && /SCRIPT ERROR|Parse Error/i.test(m.text())) errors.push(m.text());});
    await page.goto(URL);
    await selectCharacter(page,'Male','Red');
    const start = await diagnostics(page);
    if (!start.hud_status_rect || !start.hud_quest_rect || !start.gm_button_visible)
      throw Error('Existing gameplay HUD or offline GM control missing');
    // Toolbar slot 2 is now CHARACTER STATUS (not Settings).
    // The independent PNG has a native Godot caption, and the Status click
    // opens the existing 3D character / equipment / 200-slot Bag workspace.
    const statusReady = await page.evaluate(() => window.leoSettingsRich);
    if(!statusReady || statusReady.open || statusReady.native_caption !== 'ตัวละคร' || statusReady.icon_role !== 'Status')
      throw Error('Status shortcut did not initialize: '+JSON.stringify(statusReady));
    if(start.gm_button_rect[0] + start.gm_button_rect[2] > statusReady.header[0] + 2)
      throw Error('GM and Character Status shortcut overlap: '+JSON.stringify({gm:start.gm_button_rect,status:statusReady.header}));
    await clickGodot(page, [statusReady.header[0] + statusReady.header[2]/2,
                             statusReady.header[1] + statusReady.header[3]/2]);
    await page.waitForFunction(() => window.leoDiagnostics?.silver?.open === true, null, {timeout:15000});
    await page.waitForFunction(() => window.leoSettingsRich?.icon_visible === false &&
      window.leoMainRichNav?.gm_icon_visible === false &&
      window.leoMainRichNav?.icons_visible === false, null, {timeout:10000});
    await page.screenshot({path:'build/leo-status-quick-open.png'});
    await closeBag(page);
    await page.waitForFunction(() => window.leoSettingsRich?.icon_visible === true &&
      window.leoMainRichNav?.gm_icon_visible === true &&
      window.leoMainRichNav?.icons_visible === true, null, {timeout:10000});
    // Eight-button nav: illustrated transparent PNGs with native Godot GridContainer Label overlays.
    const navStart = await page.evaluate(() => window.leoMainRichNav);
    const requiredIcons = ['Bag','Menu','Guild','Party','Friends','Notice'];
    if(!navStart || requiredIcons.some(id => !navStart.buttons[id]) || !navStart.legacy_menu_hidden)
      throw Error('Rich main icons or legacy hamburger replacement missing: '+JSON.stringify(navStart));
    await page.waitForFunction(() => window.leoMainRichNav?.native_grid && window.leoMainRichNav.buttons.Bag[2] >= 70, null, {timeout:10000});
    // Eight distinct original artworks and eight real clickable buttons: ONE identical Y.
    const rowCheck = await page.evaluate(() => window.leoMainRichNav);
    if(!rowCheck.standalone_art || !rowCheck.same_row || rowCheck.all_slots.length !== 8)
      throw Error('Shared eight-icon row missing: '+JSON.stringify(rowCheck));
    const inOrder=[start.gm_button_rect,statusReady.header,...['Bag','Menu','Guild','Party','Friends','Notice'].map(k=>rowCheck.buttons[k])];
    for(let i=0;i<inOrder.length;i++){
      const r=inOrder[i];
      if(Math.abs(r[1]-inOrder[0][1])>2 || Math.abs(r[3]-inOrder[0][3])>2)
        throw Error('Eight main buttons must share the SAME vertical level/height: '+JSON.stringify(inOrder));
      if(i>0 && r[0]<inOrder[i-1][0]+inOrder[i-1][2]-2)
        throw Error('Main icons overlap or are not ordered GM,Character,Bag,Menu,Guild,Party,Friends,Notice: '+JSON.stringify(inOrder));
    }
    const nativeCaptions = await page.evaluate(() => window.leoMainRichNav.caption_texts);
    const navRectangles = await page.evaluate(() => window.leoMainRichNav.buttons);
    const overlaps = (a,b) => a[0] < b[0]+b[2] && a[0]+a[2] > b[0] && a[1] < b[1]+b[3] && a[1]+a[3] > b[1];
    for(const [name, rect] of Object.entries(navRectangles)) {
      if(overlaps(rect,start.gm_button_rect) || overlaps(rect,statusReady.header))
        throw Error('Illustrated main icon overlaps GM/Character: '+name+' '+JSON.stringify({rect,gm:start.gm_button_rect,status:statusReady.header}));
    }
    for(const [id, expected] of Object.entries({Bag:'กระเป๋า',Menu:'เมนู',Guild:'กิลด์',Party:'ปาร์ตี้',Friends:'เพื่อน',Notice:'ประกาศ'}))
      if(nativeCaptions[id] !== expected) throw Error('Native Godot label missing: '+id+' '+JSON.stringify(nativeCaptions));
    // Independent original PNG assets, all with transparent background and native text overlays.
    const fs = require('fs');
    const srcHashes = new Set();
    for(const asset of ['gm','status','bag','menu','guild','party','friends','notice']) {
      const p='assets/ui/main_nav/standalone/'+asset+'.png';
      if(!fs.existsSync(p))throw Error('Standalone icon missing: '+p);
      const bytes=fs.readFileSync(p);
      const png=PNG.sync.read(bytes);
      if(png.data[3]>5 || png.width!==320 || png.height!==320)
        throw Error('Each independent standalone icon must have 320x320 transparent PNG backing: '+p);
      const hash=require('crypto').createHash('sha256').update(bytes).digest('hex');
      if(srcHashes.has(hash))throw Error('Two buttons share a duplicated/cropped sprite: '+p);
      srcHashes.add(hash);
    }
    const pressIcon = async id => {
      const state = await page.evaluate(() => window.leoMainRichNav);
      const r = state.buttons[id];
      await clickGodot(page, [r[0]+r[2]/2, r[1]+r[3]/2]);
      await page.waitForFunction(expected => window.leoMainRichNav?.menu === expected,id,{timeout:15000});
    };
    await page.screenshot({path:'build/leo-primary-icons-desktop.png'});
    await pressIcon('Bag');
    let bagNav = await page.evaluate(() => window.leoMainRichNav);
    const expectedBag = ['Bag','Storage','Trade','Status','Shop','Cash','Pet','Skills'];
    if(bagNav.rows !== 8 || JSON.stringify(bagNav.items) !== JSON.stringify(expectedBag))
      throw Error('Bag rich menu contents changed: '+JSON.stringify(bagNav));
    await page.screenshot({path:'build/leo-bag-rich-desktop.png'});
    await pressIcon('Menu');
    let mainNav = await page.evaluate(() => window.leoMainRichNav);
    if(mainNav.rows !== 6 || JSON.stringify(mainNav.items) !== JSON.stringify(['World','Warp','Quest','Auto','Connect','Settings']))
      throw Error('Main menu must preserve map, warp, quest, auto-hunt, connect, settings: '+JSON.stringify(mainNav));

    // Opening a rich dropdown must move both high-layer icons behind it.
    await page.waitForFunction(() => window.leoSettingsRich?.icon_visible === false &&
      window.leoMainRichNav?.gm_icon_visible === false, null, {timeout:10000});
    await page.waitForFunction(() => window.leoMainRichNav?.row_rects?.length === 6, null, {timeout:10000});
    const settingsRow = (await page.evaluate(() => window.leoMainRichNav)).row_rects[5];
    await clickGodot(page,[settingsRow[0]+settingsRow[2]/2,settingsRow[1]+settingsRow[3]/2]);
    await page.waitForFunction(() => window.leoSettingsRich?.open === true,null,{timeout:10000});
    const openedSettings = await page.evaluate(() => window.leoSettingsRich);
    if (openedSettings.rows !== 10 || !openedSettings.settings_available)
      throw Error('Existing rich Settings submenu was lost: '+JSON.stringify(openedSettings));
    if(openedSettings.panel[1] < openedSettings.header[1] + openedSettings.header[3] - 2)
      throw Error('Settings rows do not drop underneath the header');
    const settingsCapture = PNG.sync.read(await page.screenshot({path:'build/leo-settings-rich-desktop.png'}));
    const sample = (x,y) => {
      const pixel = (Math.round(y) * settingsCapture.width + Math.round(x)) * 4;
      return [...settingsCapture.data.slice(pixel,pixel+3)];
    };
    const goldSamples = [[openedSettings.panel[0]+openedSettings.panel[2]-80,openedSettings.panel[1]+30],
                         [openedSettings.panel[0]+openedSettings.panel[2]-80,openedSettings.panel[1]+88]];
    if(!goldSamples.map(([x,y])=>sample(x,y)).some(([r,g,b])=>r>155 && g>80 && b<140))
      throw Error('Settings submenu lost its golden layers');
    await clickGodot(page,[openedSettings.header[0] + openedSettings.header[2]/2,
                           openedSettings.header[1] + openedSettings.header[3]/2]);
    await page.waitForFunction(() => window.leoSettingsRich?.open === false,null,{timeout:10000});
    await page.screenshot({path:'build/leo-main-menu-rich-desktop.png'});
    for(const [name, count] of [['Guild',3],['Party',2],['Friends',2],['Notice',2]]) {
      await pressIcon(name);
      const social = await page.evaluate(() => window.leoMainRichNav);
      if(social.rows !== count)throw Error('Independent '+name+' main button not functional: '+JSON.stringify(social));
    }
    { // Clicking the already-open Notice icon collapses to the EMPTY menu id.
      const nav = await page.evaluate(() => window.leoMainRichNav);
      const r = nav.buttons.Notice;
      await clickGodot(page, [r[0] + r[2] / 2, r[1] + r[3] / 2]);
      await page.waitForFunction(() => window.leoMainRichNav?.open === false, null, {timeout:15000});
    }
    await page.locator('canvas').focus();
    await openBag(page);
    await page.waitForFunction(() => window.leoMainRichNav?.icons_visible === false, null, {timeout:10000});
    let d = await diagnostics(page);
    if (!d.silver.open || d.silver.extension || d.silver.slots !== 100 || d.silver.pages !== 2 || d.silver.equipment !== 14)
      throw Error('Silver Bag did not render seven parallel equipment pairs and 100 slots: '+JSON.stringify(d.silver));
    if (d.silver.menus !== 14 || d.silver.menu_icons !== 14 || d.silver.accessories !== 5)
      throw Error('Sidebar must have 14 original PNG icons and jewelry row needs five slots: '+JSON.stringify(d.silver));
    if (!d.silver.portrait_meshes || d.silver.portrait_meshes < 6)
      throw Error('Live character preview is missing its meshes');
    // The portrait must actually be rendered before calling desktop QA green.
    // This is the blank yellow-highlighted region the player reported.
    await page.waitForTimeout(1000);
    const portraitImage = await inspectAvatarPixels(page,d.silver.portrait_rect);
    if(portraitImage.skinPixels<80)
      throw Error('Character portrait is blank on PC despite mesh nodes: '+JSON.stringify(portraitImage));
    const portraitBounds=d.silver.portrait_rect;
    const warrior=d.silver.warrior_rects.hat;
    const fashion=d.silver.fashion_rects.fashion_hat;
    if(!warrior||!fashion||warrior[0]+warrior[2]>portraitBounds[0]+2 || fashion[0]<portraitBounds[0]+portraitBounds[2]-2)
      throw Error('Warrior equipment must be LEFT of portrait and fashion RIGHT: '+JSON.stringify({warrior,portraitBounds,fashion}));
    let lastX=-Infinity;
    for(const id of ['ring','bracelet_left','accessory','bracelet_right','ring_right']){
      const rect=d.silver.accessory_rects[id];
      if(!rect||rect[0]<=lastX)throw Error('Jewelry missing or in wrong order: '+id+' '+JSON.stringify(d.silver.accessory_rects));
      lastX=rect[0];
    }
    await page.screenshot({path:'build/leo-silver-character-and-jewelry.png'});
    if (d.silver.main_rect[0] < 0 || d.silver.main_rect[2] > d.viewport_size[0]+1)
      throw Error('Main base outside screen: '+JSON.stringify(d.silver.main_rect));
    await page.screenshot({path:'build/leo-dual-bag-desktop.png'});
    const initialCamera = d.camera_zoom;
    await page.mouse.move(600,400);
    await page.mouse.wheel(0,-300);
    await page.waitForTimeout(250);
    if (Math.abs((await diagnostics(page)).camera_zoom - initialCamera) > .02)
      throw Error('Inventory scroll must not zoom world camera');
    await clickGodot(page,d.silver.actions.SilverNextPage);
    await page.waitForFunction(()=>window.leoDiagnostics.silver.page === 2,null,{timeout:15000});
    d=await diagnostics(page);
    if(d.silver.slots !== 100)throw Error('Second inventory page does not contain 100 slots');
    await clickGodot(page,d.silver.actions.SilverPrevPage);
    await page.waitForFunction(()=>window.leoDiagnostics.silver.page === 1,null,{timeout:15000});
    for(const [button,mode] of [['SilverNavStorage','Storage'],['SilverNavTrade','Trade'],['SilverNavQuest','Quest']]){
      d=await diagnostics(page);
      await clickGodot(page,d.silver.actions[button]);
      await page.waitForFunction(m=>window.leoDiagnostics.silver.extension && window.leoDiagnostics.silver.mode === m,mode,{timeout:15000});
    }
    d=await diagnostics(page);
    if (d.silver.main_rect[0] + d.silver.main_rect[2] > d.silver.extension_rect[0]+2)
      throw Error('Extension overlaps the main panel');
    await page.screenshot({path:'build/leo-inventory-extension-desktop.png'});
    await closeBag(page);
    // Test actual Web keyboard movement, not just menu shortcuts.
    await page.locator('canvas').focus();
    let movementStart = await diagnostics(page);
    await page.keyboard.down('w');
    try {
      await page.waitForFunction(p=>Math.hypot(window.leoDiagnostics.position[0]-p[0],window.leoDiagnostics.position[2]-p[2])>0.4,movementStart.position,{timeout:10000});
    } finally { await page.keyboard.up('w'); }
    await page.waitForTimeout(350);
    movementStart = await diagnostics(page);
    await page.keyboard.down('Shift');
    await page.keyboard.down('a');
    try {
      await page.waitForFunction(p=>Math.hypot(window.leoDiagnostics.position[0]-p[0],window.leoDiagnostics.position[2]-p[2])>0.6,movementStart.position,{timeout:10000});
    } finally { await page.keyboard.up('a'); await page.keyboard.up('Shift'); }
    await page.waitForTimeout(300);
    const clickStart = await diagnostics(page);
    const ground = [...clickStart.ground_points].sort((a,b)=>a[0]-b[0]).find(p=>!clickStart.visible_targets.some(t=>Math.hypot(t.point[0]-p[0],t.point[1]-p[1])<70));
    if(!ground) throw Error('No unobstructed ground point for PC click test');
    await clickGodot(page,ground);
    await page.waitForFunction(p=>Math.hypot(window.leoDiagnostics.position[0]-p[0],window.leoDiagnostics.position[2]-p[2])>0.3,clickStart.position,{timeout:10000});
    await page.keyboard.press('Escape');
    await page.waitForFunction(()=>!window.leoDiagnostics.click_moving,null,{timeout:10000});
    const yawStart = (await diagnostics(page)).yaw;
    await page.mouse.move(700,400);
    await page.mouse.down({button:'right'});
    await page.mouse.move(770,400,{steps:5});
    await page.mouse.up({button:'right'});
    await page.waitForFunction(y=>Math.abs(window.leoDiagnostics.yaw-y)>0.1,yawStart,{timeout:10000});
    if((await diagnostics(page)).click_moving) throw Error('Right mouse camera drag triggered walking');
    await page.mouse.move(700,400);
    await page.mouse.wheel(0,-300);
    await page.waitForFunction(z=>window.leoDiagnostics.camera_zoom < z,initialCamera,{timeout:15000});
    await page.screenshot({path:'build/leo-desktop.png'});
    // Existing GM controls remain available.
    d=await diagnostics(page);
    await clickGodot(page,[d.gm_button_rect[0]+d.gm_button_rect[2]/2,d.gm_button_rect[1]+d.gm_button_rect[3]/2]);
    await page.waitForFunction(()=>window.leoDiagnostics.panel==='GM',null,{timeout:15000});
    await page.screenshot({path:'build/leo-offline-gm-restored.png'});
    await page.keyboard.press('Escape');
    await page.waitForFunction(()=>window.leoDiagnostics.panel==='',null,{timeout:15000});
    // At large desktop sizes, the inventory retains its correct internal model.
    await page.setViewportSize({width:1920,height:1080});
    await page.waitForFunction(()=>window.leoDiagnostics.screen_size[0]===1920,null,{timeout:15000});
    await openBag(page);
    d=await diagnostics(page);
    if(d.silver.slots!==100 || d.silver.equipment!==14 || d.silver.extension)
      throw Error('Resized desktop inventory lost controls');
    await closeBag(page);
    // Combat can leave the safe zone; run it last so normal monster damage cannot invalidate unrelated UI checks.
    await page.keyboard.press('Tab');
    await page.waitForFunction(()=>window.leoDiagnostics.target>=0,null,{timeout:10000});
    await page.keyboard.press('f');
    await page.waitForFunction(()=>window.leoDiagnostics.attacking,null,{timeout:10000});
    await page.keyboard.press('Escape');
    await context.close();
    // Landscape touch.
    const mobile=await browser.newContext({viewport:{width:1280,height:720},isMobile:true,hasTouch:true});
    const touchPage=await mobile.newPage();currentPage=touchPage;
    touchPage.on('pageerror',e=>errors.push('Landscape touch: '+e.message));
    await touchPage.goto(URL);
    await selectCharacter(touchPage,'Male','Blue',true);
    await openBag(touchPage);
    d=await diagnostics(touchPage);
    if(!d.silver.open || d.silver.slots!==100 || d.silver.equipment!==14)
      throw Error('Landscape mobile Bag failed');
    await touchPage.screenshot({path:'build/leo-mobile.png'});
    await closeBag(touchPage);
    // Drive a real Chromium touch gesture. The stick is anchored to the
    // bottom left of the landscape safe viewport (1280 x 720).
    const cdp = await mobile.newCDPSession(touchPage);
    const beforeTouch = await diagnostics(touchPage);
    const x = 78 * beforeTouch.screen_size[0] / beforeTouch.viewport_size[0];
    const y = (beforeTouch.viewport_size[1]-98) * beforeTouch.screen_size[1] / beforeTouch.viewport_size[1];
    const pt = (a,b,id=0) => ({x:a,y:b,id});
    await cdp.send('Input.dispatchTouchEvent',{type:'touchStart',touchPoints:[pt(x,y)]});
    try {
      await cdp.send('Input.dispatchTouchEvent',{type:'touchMove',touchPoints:[pt(x+45,y-30)]});
      await touchPage.waitForFunction(b=>Math.hypot(...window.leoDiagnostics.joystick)>0.1 && Math.hypot(window.leoDiagnostics.position[0]-b.position[0],window.leoDiagnostics.position[2]-b.position[2])>0.2,beforeTouch,{timeout:10000});
      const moved = await diagnostics(touchPage);
      if(Math.abs(moved.yaw-beforeTouch.yaw)>0.01 || Math.abs(moved.camera_zoom-beforeTouch.camera_zoom)>0.01)
        throw Error('Joystick movement rotated or zoomed the camera: '+JSON.stringify({before:beforeTouch.yaw,after:moved.yaw}));
    } finally { await cdp.send('Input.dispatchTouchEvent',{type:'touchEnd',touchPoints:[]}); }
    await touchPage.waitForFunction(()=>Math.hypot(...window.leoDiagnostics.joystick)<0.01,null,{timeout:10000});
    await cdp.detach();
    await mobile.close();
    // Portrait 430x932.
    const portrait=await browser.newContext({viewport:{width:430,height:932},isMobile:true,hasTouch:true});
    const portraitPage=await portrait.newPage();currentPage=portraitPage;
    portraitPage.on('pageerror',e=>errors.push('Portrait: '+e.message));
    await portraitPage.goto(URL);
    await selectCharacter(portraitPage,'Female','Purple',true);
    await portraitPage.waitForFunction(()=>window.leoDiagnostics?.orientation==='portrait',null,{timeout:60000});
    // Portrait GridContainer icons and editable Thai Label overlays remain touch-sized.
    await portraitPage.waitForFunction(()=>window.leoMainRichNav?.native_grid && window.leoMainRichNav.buttons.Bag[2] > 0,null,{timeout:15000});
    const portraitNav = await portraitPage.evaluate(()=>window.leoMainRichNav);
    const portraitDiag = await diagnostics(portraitPage);
    const portraitSettings = await portraitPage.evaluate(()=>window.leoSettingsRich);
    const sameY=[portraitDiag.gm_button_rect,portraitSettings.header,...['Bag','Menu','Guild','Party','Friends','Notice'].map(k=>portraitNav.buttons[k])];
    if(sameY.some(r=>Math.abs(r[1]-sameY[0][1])>3))
      throw Error('Portrait eight-button nav must stay on one horizontal level: '+JSON.stringify(sameY));
    const mobileIconWidth = portraitNav.buttons.Bag[2] * portraitDiag.screen_size[0] / portraitDiag.viewport_size[0];
    if (mobileIconWidth < 35 || mobileIconWidth > 95)
      throw Error('New main icon must be touch-sized on portrait phones: '+JSON.stringify({mobileIconWidth,portraitNav,portraitDiag}));
    await portraitPage.screenshot({path:'build/leo-portrait.png'});
    const touchBag = portraitNav.buttons.Bag;
    await clickGodot(portraitPage,[touchBag[0]+touchBag[2]/2,touchBag[1]+touchBag[3]/2]);
    await portraitPage.waitForFunction(()=>window.leoMainRichNav?.menu==='Bag',null,{timeout:15000});
    await portraitPage.screenshot({path:'build/leo-portrait-rich-bag.png'});
    await clickGodot(portraitPage,[touchBag[0]+touchBag[2]/2,touchBag[1]+touchBag[3]/2]);
    await portraitPage.waitForFunction(()=>window.leoMainRichNav?.open===false,null,{timeout:15000});
    await openBag(portraitPage);
    d=await diagnostics(portraitPage);
    if(d.silver.slots!==100 || d.silver.equipment!==14 || d.silver.extension)
      throw Error('Portrait silver inventory not initialized: '+JSON.stringify(d.silver));
    await portraitPage.screenshot({path:'build/leo-portrait-bag.png'});
    await closeBag(portraitPage);
    await portrait.close();
    if(errors.length)throw Error(errors.join('\n'));
    completed=true;
    console.log('BROWSER TESTS: silver inventory 100+100, 14 equipment slots, 3 extension modes, GM, camera input, desktop, landscape touch and portrait passed');
  } finally {
    if(!completed && currentPage && !currentPage.isClosed()){
      try{
        console.log('FAILURE_DIAGNOSTICS',JSON.stringify(await diagnostics(currentPage)));
        await currentPage.screenshot({path:'build/browser-failure.png'});
      }catch(e){console.log('Could not capture failure screenshot',e.message);}
      console.log('FAILURE_ERRORS',JSON.stringify(errors));
    }
    if(browser)await browser.close();
    server.kill();
  }
})().catch(e=>{console.error(e);process.exit(1)});
