"""SOKOBAN started from the desktop, and its first level solved."""

# Its file would have it go on where someone left off.
WITHOUT = ['sokoban.dat']

MOVES = 'SAWDDDSAWAASSDWAWDWWASDSSDDWASAWW'


def play(vice):
    vice.glide(146, 100, 20)
    vice.recording = True
    vice.wait(25)
    vice.open_filer()
    vice.start('SOKOBAN')
    with vice.cut():
        vice.wait_for('Pushes')
    vice.wait(70)
    for key in MOVES:
        vice.press(key)
    vice.wait_for('Solved!', 60)
    vice.wait(120)
