# Playtest checklist (two real PCs over Steam)

Run this together on two Windows PCs on **different networks**. Tick boxes, note problems as GitHub
issues (Bug template) with the host's log (`%APPDATA%\Godot\app_userdata\Landfall\logs\godot.log`).

Host = **H**, friend = **F**. Use the CI build or both run the same commit from the editor.

## 0. Setup
- [ ] Both have Steam running and logged in; both have `steam_appid.txt` (480) next to the exe/project
- [ ] Main menu shows "Steam: connected" on both (needs two different Steam accounts)
- [ ] Esc → Controls lists every key; check it matches what the keys really do
- [ ] Graphics preset set (Settings → Graphics); FPS acceptable on both PCs (F3 shows debug)

Shortcut for checking late-game content: the host can launch with `--cheats` (F6 kit + all blueprints,
F7 storm phase, F8 +6 h, F9 refill; host only). Do the normal run without it first.

## 1. Connect
- [ ] H: Host (Steam) → New world "playtest1" (Normal; try a Relaxed world another time if survival feels too punishing)
- [ ] H: Pause → Invite friends → F receives invite → accepts → F loads into H's world
- [ ] F leaves; H copies the lobby code; F: Join by code → joins again
- [ ] F: right-click H in Steam friends → Join Game → works
- [ ] Both see each other's avatar and name tag moving smoothly
- [ ] Each presses **T** at something: the other gets a toast, a beam in the pinger's colour and "<name> ping" on the compass

## 2. Survive and gather
- [ ] Oxygen drains outside the pod; refills inside the pod; HUD warns at low O2
- [ ] Hunger and thirst drain slowly; eating a ration / drinking water restores them (Q)
- [ ] F gathers plants by hand; H breaks crash debris; both see nodes disappear (and respawn later)
- [ ] Read the 3 data logs at the crash site (L opens the log reader)

- [ ] Build menu → Oxygen Tether: chain 3–4 out from the pod; tips glow cyan, cables connect, HUD shows "Breathable air" near them; an unlinked tether stays red; removing a middle tether cuts air beyond it

- [ ] Compass at the top shows N/E/S/W, the Pod and your friend (with distance); a placed Beacon shows a light beam and appears on both compasses
- [ ] Your friend looks like an astronaut in their own suit colour; legs/arms swing when they walk; their held tool is visible

- [ ] Both players see their own pod directives and ingredient counts. The objective card follows the final survey.

- [ ] Press M: map shows POIs, paths, both players (arrows in suit colours) and your base; wheel zooms, drag pans. Right-click a landmark to pin it on your compass. Close and reopen the map, then right-click the pin to clear it.

## 3. Craft and scan
- [ ] Start with water and rations. Gather two scrap and one plant fiber. Check that the compass directs you back to the pod and the damaged fabricator selects the scanner.
- [ ] Print a scanner. Swap tools repeatedly, including a slot with no item, and check that the selected item appears promptly. Cancel a scan midway and confirm both gauges clear.
- [ ] Make rope in the backpack. Print a pickaxe and a builder in the pod. Check that the pod cannot print metal plates.
- [ ] Mine rock and copper/iron ore with the pickaxe
- [ ] Scan: crashed fabricator, 2 tank fragments, Mender Frond, solar array, 2 extractor fragments
- [ ] Research screen (J) shows locked blueprints with hints, and unlocked ones
- [ ] Each player's unlocks are their own (F's scan unlocks for F)
- [ ] Build a Fabricator using 4 scrap and 2 quartz. Print a second scanner in less time than in the pod, then make metal plates and an unlocked O2 tank. Equip it and check the oxygen bar grows.
- [ ] Survey landmarks and check the suit rewards at 1, 3 and 6 in Discoveries. Rejoin and verify the same benefits.

## 4. Build a base
- [ ] Place foundations (snap), walls, a door wall (door opens), floor, ramp, roof
- [ ] Inside the closed base: oxygen refills (HUD shows "Breathable air | Sheltered")
- [ ] Deconstruct a wall → materials refunded; deconstruct a crate with items in it → the items land in your backpack
- [ ] Both see all pieces; F builds too

- [ ] Put metal plates in a crate next to the Fabricator, empty your backpack of them: the Fabricator panel says "Backpack + 1 nearby crate", counts the crate's plates and crafts with them
- [ ] Storage crate: "Deposit matching" moves backpack stone/fiber into a crate that already has some; "Take all" empties it

## 5. Power and automation
- [ ] Solar panel + biomass generator; power pole links them; machines show "Powered"
- [ ] Auto-extractor next to an ore vein → smelter → storage crate; ingots accumulate in the crate
- [ ] Walk far away (≥150 m) for 2 minutes; come back; more ingots than before
- [ ] Oxygenator makes air breathable around it when powered
- [ ] Expedition: follow the path north (or follow the red distress beam) to the aft section wreck (~200 m; bring an O2 tank or chain tethers). Read the pilot's log, scan both condensers (Life Support) and the drill rig (Mining Drill)
- [ ] Wreck Crawlers attack near the aft wreck (also by day); run ~25 m away and they give up; kill one for scrap + wire
- [ ] Scan the thruster by the aft engines, craft a Thruster Pack, equip it (Tab): hold Space mid-jump to fly; the other player sees blue flames
- [ ] Kill a drifter (knife): it drops Drifter Meat; 2 meat in the Field Cooker make a Drifter Roast
- [ ] Build a Field Cooker, put 2 bio-paste + a water bulb in: Hearty Stew comes out; eating it shows "Well fed 5:00" on the HUD
- [ ] Powered Water Condenser fills with filtered water and a Hydroponic Bed with bio-paste; the mining drill breaks rocks in half the hits

## 6. Night
- [ ] Shortly before dark a "Dusk" toast warns you; at nightfall a toast says how to stay safe
- [ ] Night falls: darker, fog, glowing flora; a predator appears
- [ ] It attacks a player; you can fight it off (knife/pickaxe) or hide inside the base
- [ ] Die on purpose (stay outside without O2): backpack drops; respawn at the pod; recover backpack

- [ ] Place a Glow Lamp (needs a glow crystal from the cave): a predator circles outside its light and doesn't attack you inside it
- [ ] Press E on your cot by day: "Respawn point set" and "Your cot" appears on the compass and map (M). Die away from it: you respawn next to the cot, not the pod
- [ ] Both build a Sleeping Cot; at night H sleeps (E) → "Sleeping 1/2"; F sleeps too → jumps to dawn, Day +1

- [ ] Dust storm (wait ~8-15 min, or host debug): warning toast, orange fog on both screens, "DUST STORM" on the HUD, O2 falls faster outside, normal inside the base / on tethers; solar panels show "(dust)" and lower output; stalkers show up even by day

- [ ] Battery: solar + battery + oxygenator; by day the battery status says "charging", after dark the oxygenator stays on and the battery says "supplying"
- [ ] Finale: scan the artifact, forge 4 alien alloy, build a Signal Array on 2 solar panels in daylight; status counts "Charging N%", after 90 s a teal beam appears and *Signal Sent* opens for both players

## 7. Save and rejoin
- [ ] H: Pause → Save; note F's inventory, position and unlocks
- [ ] F quits; H quits to desktop
- [ ] H: Host (Steam) → Load "playtest1"; F rejoins
- [ ] F's inventory, position, stats and unlocks restored; base, machines (with contents), time of day restored

## 8. Feel and sound
- [ ] Footsteps, gather hits, craft/build/scan sounds, hurt and low-O2 beep are audible; menu clicks, door slides, scanner hum and machine hum near a powered base; volume sliders work
- [ ] F (flashlight) works at night and the other player sees your beam

## 9. Fallback
- [ ] Close Steam; start the game: menu says Steam unavailable; Solo and Direct IP still work
- [ ] LAN only: Host (Direct IP) and Join (Direct IP) on the same network
