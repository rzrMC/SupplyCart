# Changelog

## 0.1.2
- Bug reports got a lot easier. Ctrl+Shift+F5 makes `report.txt` and a `Report a bug.url` link that opens the bug form with your versions, install and mod list already filled in
- New log system, the same one in all of my mods. With more than one of them you get one report and one message instead of one from each, with everything they did in one list

## 0.1.1
- Fixed: if you pushed a cart and then left the game without pressing Save first, the cart could be a plain supply shelf the next time you loaded. The game saves itself when you leave, but where your carts stood wasn't saved along with it. Now it is
- Bug reports also find my other mods when they were installed by hand

## 0.1.0
- First version: a supply cart you build from the Supplies tab ($400), load like a supply shelf, and push around with H
- It's the game's own supply shelf with a cart look (trays with two bays, 15 cm casters with brakes, a rubber grip handle), so parts go on and off with E like on any shelf
- Its own picture in the build menu, and a cart-shaped ghost while you place it
- Smooth pushing: the cart is moved every frame, in step with you, and stops at anything in the way
- Every supply item in the game fits, at full stacks and in every state (tested one by one)
- Stops at walls and machines, parks on the build grid, and remembers its carts per save
- A key hint when you look at a cart, and settings in the ModRack launcher
- Ctrl+Shift+H turns a supply shelf into a cart and back, for a cart a save lost track of
- Logs, a crash recorder and a one-file bug report (Ctrl+Shift+F5), shared with my other mods (rzrlog)
