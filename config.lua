Config = {}

-- 'en' or 'ja'
Config.Locale = 'en'

-- ACE group that can add races, enter results and place things
Config.AdminGroup = 'group.admin'

Config.Bet = {
    unit = 100,              -- stakes are multiples of this; payouts are per this amount
    min = 100,
    maxPerTicket = 1000000,
    maxPerRace = 5000000,    -- total per character and race
    closeBefore = 60,        -- seconds before post time when betting closes
}

-- Ticket types. Remove a line to stop selling that type. ordered: the order matters; waku: bet on brackets
Config.Kinds = {
    { id = 'win',      picks = 1, ordered = true },
    { id = 'place',    picks = 1, ordered = true },
    { id = 'wakuren',  picks = 2, ordered = false, waku = true },
    { id = 'umaren',   picks = 2, ordered = false },
    { id = 'wide',     picks = 2, ordered = false },
    { id = 'umatan',   picks = 2, ordered = true },
    { id = 'trio',     picks = 3, ordered = false },
    { id = 'trifecta', picks = 3, ordered = true },
}

-- Optional URL that returns races and results as JSON (see README). nil: admins enter everything in the admin screen
Config.FeedUrl = nil
Config.FeedInterval = 60   -- seconds

-- Races listed, in days before and after now
Config.ListDaysBefore = 3
Config.ListDaysAfter = 6

-- Optional link to a live broadcast, opened in the player's browser. Hidden from players whose statebag `streamer` is true
Config.LiveUrl = nil

-- The racetrack. label = nil uses the text in locales.lua
Config.Venue = {
    label = nil,
    blip = { coords = vec3(1092.97, 195.19, 80.99), sprite = 684, color = 2, scale = 0.8 },
    window = vec4(1092.97, 195.19, 79.99, 150.0),   -- betting clerk; admins can move it with /keiba window
    pedModel = `s_f_y_casino_01`,
}

-- TV with the race list. Admins place it with /keiba board
Config.Board = {
    coords = vec3(1095.0, 192.0, 82.5), heading = 150.0,
    model = `ex_prop_ex_tv_flat_01`, renderTarget = 'ex_tvscreen',
    turn = 180.0,
    wallGap = 0.05,
    showDistance = 40.0,
}

-- /keiba gate removes a fence prop, /keiba door adds a walk-through point to a gate that cannot be removed
Config.Gate = { range = 350.0, max = 40, maxDoors = 10 }

-- Big screens placed with /keiba big. pages: from left to right, 'next' (next race), 'result' (latest result) or 'all' (race list)
Config.Big = { range = 600.0, max = 6, showDistance = 250.0, pages = { 'next', 'result' } }

-- Phone app (sky_phone). Skipped when sky_phone is not running
Config.PhoneApp = { enabled = true, id = 'vvil-keiba' }
