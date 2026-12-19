-- Independent of Isaac Speedrun AI. Use only in single-player test runs.
return {
    startEnabled = false,
    speed = 2,
    steps = {2, 3, 4, 5, 6, 7, 8, 9, 10, 12, 14, 15, 16, 18, 20, 22, 24, 30, 40, 50, 60},
    batchMs = 50, -- yield to normal rendering after a long batch
    toggle = Keyboard.KEY_F9,
    cycle = Keyboard.KEY_F10,
    showHud = true,
    logStats = true,
}
