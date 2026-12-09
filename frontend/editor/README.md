# Track editor

Press **T** on the main menu with a cheat save or while in an online party. The editor opens Easy Street. **File** can open another original course, save a copy in `user://tracks/`, or exchange an entire course as JSON. In the Ticket Office, **Load JSON** starts a saved custom race.

## Editing

- Right-drag to look around. **WASD** flies, **Q/E** moves vertically, **Shift** accelerates, and the wheel steps forward or backward. **F** eases the camera onto the selection. Set both flight speeds in **File → Preferences**.
- Hover at the right edge to reveal the browser. Choose a category, filter by name, and hover an asset for a preview. Click an asset and then click in the viewport to place it. Tiles can join the last AI route endpoint. Select **No waypoints** to place geometry alone.
- **Select**, **Move**, and **Rotate** all allow picking. Shift-click extends a selection. Shift-drag draws a selection rectangle. Clicking empty space clears the selection. Drag a gizmo handle to constrain the transform to an axis.
- **Objects** lists props and AI waypoints beneath their tiles. Locking an item in the inspector protects it from viewport selection. Select the item in the tree to edit or unlock it. **Advanced** contains tile collision and per-instance prop settings. Scales are multipliers, mass is in kilograms, distances are metres and rotations are degrees.
- **Ctrl+D** duplicates the selection. **Ctrl+C** copies it into the editor and **Ctrl+V** places it at the cursor. **Delete** removes the selection. **Ctrl+Z** undoes an edit and **Ctrl+Shift+Z** redoes it. Moving tiles carries their attached props by default. Change this in Preferences.
- **Track data** edits the event and environment. **Sky** previews those settings locally. **Play → From here** skips the briefing and countdown and puts you on the road at the active selection. Select a tile or waypoint to start there, or select a prop to start just before it. **F5** returns to the same document.

## Party editing

The first party member to open the editor hosts the document. Other members press **T** to join. Guests can place, transform and remove objects, edit track data, and save a local copy. The host controls opening or replacing the shared track. Concurrent edits to separate fields can merge. When two edits conflict, the editor displays the accepted version.

**Play → Together** starts a race when everyone in the editor votes. Votes expire after ten seconds without a new vote. Drivers can return individually. Other editors see their playtest status above their camera position. If the host leaves, a remaining editor takes over the current document.

Track files retain their version 1 format. Optional metadata follows an individual tile, prop or waypoint row. Older tracks inherit the shipped prop definitions. The editor uses the same track validation, assets, and collision settings as the playable custom race.
