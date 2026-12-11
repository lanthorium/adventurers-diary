local T = ...
local Check, Eq, mock = T.Check, T.Eq, T.mock
local ns = T.Boot()
local Diary = ns.UI.YourDiary
local journey = ns.Journey.Begin(ns.ownGUID, mock.now, 8, 1429)
local chains = {
    { name = "Milly’s harvest", map = 1429, steps = {
        { 3903, "Milly Osworth", 9296, "Milly Osworth", "Willem sent me to Milly Osworth" },
        { 3904, "Milly's Harvest", 9296, "Milly Osworth", "I brought Milly her crates of grapes" },
        { 3905, "Grape Manifest", 952, "Brother Neals", "I delivered Milly’s grape manifest to Brother Neals" },
    } },
    { name = "Maybell and Tommy Joe", map = 1429, steps = {
        { 106, "Young Lovers", 252, "Tommy Joe Stonefield", "I carried Maybell’s letter to Tommy Joe" },
        { 111, "Speak with Gramma", 248, "Gramma Stonefield", "I asked Gramma Stonefield for help" },
        { 107, "Note to William", 253, "William Pestle", "I took Gramma’s note to William Pestle" },
        { 112, "Collecting Kelp", 253, "William Pestle", "I brought William the crystal kelp" },
        { 114, "The Escape", 251, "Maybell Maclure", "I delivered William’s invisibility potion to Maybell" },
    } },
    { name = "The sleeping druids", map = 1438, steps = {
        { 475, "A Troubling Breeze", 2107, "Gaerolas Talvethren", "I found Gaerolas Talvethren in Starbreeze Village" },
        { 476, "Gnarlpine Corruption", 2078, "Athridas Bearmantle", "I brought Athridas the warning Gaerolas was too wounded to carry" },
        { 483, "The Relics of Wakening", 2078, "Athridas Bearmantle", "I gave Athridas the Relics of Wakening from the barrow" },
        { 486, "Ursal the Mauler", 2078, "Athridas Bearmantle", "I brought Athridas word that Ursal the Mauler was dead" },
    } },
    { name = "Tarindrella’s investigation", map = 1438, steps = {
        { 458, "The Woodland Protector", 1992, "Tarindrella", "I found Tarindrella in Shadowglen" },
        { 459, "The Woodland Protector", 1992, "Tarindrella", "I brought Tarindrella the Fel Moss" },
        { 97977, "Nature's Call", 1992, "Tarindrella", "I brought Tarindrella the Gnarlpine totems" },
    } },
    { name = "Windsor’s escape", map = 1428, steps = {
        { 4241, "Marshal Windsor", 9023, "Marshal Windsor", "I found Marshal Windsor in a cell beneath Blackrock Mountain" },
        { 4242, "Abandoned Hope", 9560, "Marshal Maxwell", "I carried Windsor’s bad news back to Marshal Maxwell" },
        { 4264, "A Crumpled Up Note", 9023, "Marshal Windsor", "I gave Windsor the crumpled note" },
        { 4282, "A Shred of Hope", 9023, "Marshal Windsor", "I brought Windsor the lost information" },
        { 4322, "Jail Break!", 9560, "Marshal Maxwell", "I reported Windsor’s escape from Blackrock Depths to Marshal Maxwell" },
    } },
    { name = "The Twilight texts", map = 1451, steps = {
        { 8318, "Secret Communication", 15306, "Bor Wildmane", "I delivered the Twilight’s coded pages to Bor Wildmane" },
        { 8323, "True Believers", 15194, "Hermit Ortell", "I brought Hermit Ortell the encrypted texts" },
        { 8324, "Still Believing", 15194, "Hermit Ortell", "I left the Twilight’s coded pages with Ortell" },
    } },
    { name = "Blackmaw’s roots, Alliance", map = 1448, steps = {
        { 92345, "Beneath Nordrassil", 4217, "Mathrengyl Bearwalker", "I brought the question of what was growing beneath Nordrassil to Mathrengyl Bearwalker" },
        { 92344, "Get to the Roots of It", 4217, "Mathrengyl Bearwalker", "I brought Mathrengyl the Nordrassil root caps from Blackmaw Hold" },
    } },
    { name = "Blackmaw’s roots, Horde", map = 1448, steps = {
        { 92346, "Beneath Nordrassil", 5770, "Nara Wildmane", "I sought Nara Wildmane’s counsel" },
        { 92343, "Get to the Roots of It", 5770, "Nara Wildmane", "I put the root caps from Blackmaw Hold in Nara Wildmane’s hands" },
    } },
    { name = "The Timbermaw counter-offensive", map = 1448, steps = {
        { 86814, "Blackmaw Counter-Offensive", 236573, "Gatekeeper Rageroar", "I reported to Gatekeeper Rageroar that the Timbermaw banner stood" },
        { 92065, "Blackmaw Reclamation", 236573, "Gatekeeper Rageroar", "I brought Rageroar Varrox Bleakhoof’s head" },
    } },
    { name = "Pix’s commissions", map = 1434, steps = {
        { 83934, "Show Me the Money!", 227853, "Pix Xizzix", "I brought Pix Xizzix a Tarnished Undermine Real" },
        { 96075, "In Demand - Blackrock Legal Records", 227853, "Pix Xizzix", "including the Bronzebeard marriage contract" },
        { 96076, "In Demand - Ancient Elven Curiosities", 227853, "Pix Xizzix", "the felvine seed, the ancient memento and the earthstone ring" },
        { 96088, "In Demand - Titan Relics", 227853, "Pix Xizzix", "I brought Pix Ysera’s Tear" },
    } },
    { name = "Shaper’s Terrace", map = 1449, steps = {
        { 95790, "Digestible Research", 8256, "Curator Thorius", "I returned the half-digested journal pages" },
        { 95924, "Panic at the Digsite", 8256, "Curator Thorius", "I reported to Thorius that the ravasaurs and Venomridge had been dealt with" },
        { 95925, "Mapping the Way Forward", 8256, "Curator Thorius", "I brought Thorius the map with the landmarks marked" },
    } },
    { name = "The ways of the Claw", map = 1450, steps = {
        { 5921, "Moonglade", 11802, "Dendrite Starblaze", "I met Dendrite Starblaze in Nighthaven" },
        { 5929, "Great Bear Spirit", 11802, "Dendrite Starblaze", "I returned to Dendrite after hearing the Great Bear Spirit’s lesson" },
        { 5931, "Back to Darnassus", 4217, "Mathrengyl Bearwalker", "I returned to Mathrengyl Bearwalker in Darnassus" },
        { 6001, "Body and Heart", 4217, "Mathrengyl Bearwalker", "Lunaclaw had been the last test for Bear Form" },
    } },
    { name = "Gakin’s binding trial", map = 1453, steps = {
        { 1688, "Surena Caledon", 6122, "Gakin the Darkbinder", "I brought Surena’s Choker to Gakin the Darkbinder" },
        { 1689, "The Binding", 6122, "Gakin the Darkbinder", "I returned the Bloodstone Choker to Gakin after the binding trial" },
    } },
    { name = "Impsy’s pet", map = 1448, steps = {
        { 8420, "Hot and Itchy", 14470, "Impsy", "the felcloth he wanted for a pet of his own" },
        { 8421, "The Wrong Stuff", 14470, "Impsy", "carve wooden eyes for his new pet" },
        { 8422, "Trolls of a Feather", 14470, "Impsy", "Back from the Sunken Temple, I gave Impsy the trolls’ voodoo feathers. He finally had the stuffing for his pet." },
    } },
    { name = "Ogtinc’s lessons for hunters", map = 1447, steps = {
        { 8151, "The Hunter's Charm", 8405, "Ogtinc", "I found Ogtinc on the cliffs in Azshara" },
        { 8153, "Courser Antlers", 8405, "Ogtinc", "a pair of Perfect Courser Antlers" },
        { 8231, "Wavethrashing", 8405, "Ogtinc", "Wavethrasher Scales from the coast of Azshara" },
        { 8232, "The Green Drake", 8405, "Ogtinc", "Morphaz’s tooth" },
    } },
    { name = "Lord Jorach’s bag and key", map = 1416, steps = {
        { 8233, "A Simple Request", 6768, "Lord Jorach Ravenholdt", "business my trainer couldn’t talk about" },
        { 8234, "Sealed Azure Bag", 8379, "Archmage Xylem", "A Timbermaw shaman had bought it as a holy relic" },
        { 8235, "Encoded Fragments", 8379, "Archmage Xylem", "undo the enchantment on Lord Ravenholdt’s bag" },
        { 8236, "The Azure Key", 6768, "Lord Jorach Ravenholdt", "the Azure Key from Morphaz’s lair" },
    } },
    { name = "Reading the Tome of Divinity", map = 1453, steps = {
        { 1641, "The Tome of Divinity", 6171, "Duthorian Rall", "gave me the Tome of Divinity in Stormwind" },
        { 1642, "The Tome of Divinity", 6171, "Duthorian Rall", "a paladin had to live by what the Light stood for" },
        { 1643, "The Tome of Divinity", 6174, "Stephanie Turner", "I found Stephanie Turner in the Trade District" },
    } },
    { name = "Duthorian’s test of courage", map = 1453, steps = {
        { 1793, "The Tome of Valor", 6171, "Duthorian Rall", "I took the Tome of Valor from Duthorian" },
        { 1649, "The Tome of Valor", 6171, "Duthorian Rall", "he meant to put my courage to the test" },
        { 1650, "The Tome of Valor", 6182, "Daphne Stilwell", "I found Daphne Stilwell at her house overlooking the Westfall shore" },
    } },
    { name = "Ravenholdt’s trial and the Syndicate", map = 1416, steps = {
        { 6681, "The Manor, Ravenholdt", 6707, "Fahrad", "I carried the seal to Fahrad at Ravenholdt Manor" },
        { 6701, "Syndicate Emblems", 6766, "Ravenholdt Guard", "I passed a Syndicate emblem to the guard at Ravenholdt" },
    } },
    { name = "Lethtendris’s web", map = 1444, steps = {
        { 7494, "Feathermoon Stronghold", 7877, "Latronicus Moonspear", "Lethtendris had fled to Dire Maul with something dangerous" },
        { 7488, "Lethtendris's Web", 7877, "Latronicus Moonspear", "the magic it had trapped flow back into the wilds" },
    } },
    { name = "Ula’elek’s gauntlets", map = 1411, steps = {
        { 1842, "Satyr Hooves", 6408, "Ula'elek", "Uncloven Satyr Hooves from Ashenvale" },
        { 1843, "Brutal Gauntlets", 6408, "Ula'elek", "wearing them would honour his ancestors" },
    } },
    { name = "Orm’s helm", map = 1456, steps = {
        { 1844, "Chimaeric Horn", 6410, "Orm Stonehoof", "the Galvanized Horn to Orm Stonehoof" },
        { 1845, "Brutal Helm", 6410, "Orm Stonehoof", "greater deeds ahead, if the Earth Mother willed it" },
    } },
    { name = "Velora’s legguards", map = 1458, steps = {
        { 1846, "Dragonmaw Shinbones", 6411, "Velora Nitely", "Sturdy Dragonmaw Shinbones from the Wetlands" },
        { 1847, "Brutal Legguards", 6411, "Velora Nitely", "if the fit was wrong" },
    } },
    { name = "Mathiel’s armour", map = 1457, steps = {
        { 1710, "Sunscorched Shells", 6142, "Mathiel", "the Sunscorched Shells from the Highperch wyverns" },
        { 1711, "Mathiel's Armor", 6142, "Mathiel", "Fire Hardened Leggings Mathiel had made" },
    } },
    { name = "The keepsake of Ras Frostwhisper", map = 1422, steps = {
        { 5462, "The Dying, Ras Frostwhisper", 11036, "Leonid Barthalomew", "I showed the Keepsake of Remembrance to Leonid" },
        { 5464, "Menethil's Gift", 11036, "Leonid Barthalomew", "now bound to the soul of Ras Frostwhisper" },
        { 5466, "The Lich, Ras Frostwhisper", 11286, "Magistrate Marduke", "I took his human head from Scholomance back to Magistrate Marduke" },
    } },
    { name = "Eva Sarkhoff’s work at Caer Darrow", map = 1422, steps = {
        { 5382, "Doctor Theolen Krastinov, the Butcher", 11216, "Eva Sarkhoff", "Her remains and Lucien’s had been put to the torch" },
        { 5515, "Krastinov's Bag of Horrors", 11216, "Eva Sarkhoff", "The bag recovered from Jandice Barov might give Eva a way to summon Kirtonos" },
        { 5384, "Kirtonos the Herald", 11216, "Eva Sarkhoff", "so I could speak to the dead of Caer Darrow" },
    } },
    { name = "Daio’s crystal prison", map = 1419, steps = {
        { 7581, "The Prison's Bindings", 14463, "Daio the Decrepit", "the satyr blood from Dire Maul’s Warpwood Quarter" },
        { 7582, "The Prison's Casing", 14463, "Daio the Decrepit", "I gave Daio the Tears of the Hederine" },
        { 7583, "Suppression", 14463, "Daio the Decrepit", "the Doomguard Commander sealed in the crystal prison" },
    } },
    { name = "The Darkspear’s basic supplies", map = 1413, steps = {
        { 98906, "The Battle for Darkspear Islands!", 275276, "Nizook Boof", "I brought Nizook Boof word of the Darkspear Islands victory" },
        { 98910, "Darkspear's Basic Care Package", nil, nil, "I claimed their basic care package" },
    } },
    { name = "Lydros’s books in Dire Maul", map = 1444, steps = {
        { 7484, "Libram of Focus", 14368, "Lorekeeper Lydros", "I brought Lorekeeper Lydros the Libram of Focus", 429 },
        { 7649, "Enchanted Thorium Platemail: Volume I", 14368, "Lorekeeper Lydros", "the plans for the Enchanted Thorium Breastplate", 429 },
        { 7650, "Enchanted Thorium Platemail: Volume II", nil, nil, "the second volume of Enchanted Thorium Platemail", 429 },
        { 7651, "Enchanted Thorium Platemail: Volume III", 14368, "Lorekeeper Lydros", "He handed me the plans for the Enchanted Thorium Helm", 429 },
    } },
    { name = "The Dawn’s commission at Light’s Hope", map = 1423, steps = {
        { 5503, "Argent Dawn Commission", 11039, "Duke Nicholas Zverenhoff", "Duke Nicholas Zverenhoff gave me the Argent Dawn Commission" },
        { 5508, "Corruptor’s Scourgestones", 11039, "Duke Nicholas Zverenhoff", "the insignia of one Scourge leader was worth a valor token" },
    } },
    { name = "The Stormpike’s recovered weapons", map = 1416, steps = {
        { 7141, "The Battle of Alterac", 13816, "Prospector Stonehewer", "I brought Prospector Stonehewer word that Drek’thar had fallen" },
        { 8271, "Hero of the Stormpike", 13816, "Prospector Stonehewer", "let me choose a weapon from the spoils of Alterac Valley" },
    } },
    { name = "The Frostwolf’s victory", map = 1416, steps = {
        { 7142, "The Battle for Alterac", 13817, "Voggah Deathgrip", "word that Vanndar Stormpike had fallen in Alterac Valley" },
        { 8272, "Hero of the Frostwolf", 13817, "Voggah Deathgrip", "For my part in the Frostwolf victory" },
    } },
    { name = "The signet from Twilight’s Run", map = 1451, steps = {
        { 8320, "Twilight Geolords", 15270, "Huum Wildmane", "ten Twilight Geolords had fallen in the camps to the west" },
        { 8321, "Vyral the Vile", 15270, "Huum Wildmane", "I brought Vyral’s signet ring to Huum Wildmane in Cenarion Hold" },
    } },
    { name = "Mayara’s search for the clasp", map = 1428, steps = {
        { 4766, "Mayara Brightwing", 9565, "Mayara Brightwing", "she had been looking for relics in the ruins of Thaurissan" },
        { 4764, "Doomrigger's Clasp", 9565, "Mayara Brightwing", "the gem-studded clasp I’d found in Blackrock Spire" },
        { 4765, "Delivery to Ridgewell", 2285, "Count Remington Ridgewell", "I carried Doomrigger’s Clasp in a crate" },
    } },
    { name = "Awbee’s account", map = 1452, steps = {
        { 5160, "The Matron Protectorate", 10929, "Haleh", "I gave Haleh one of Awbee’s scales" },
        { 5161, "Wrath of the Blue Flight", 10929, "Haleh", "accepted the Blue Dragonflight’s help" },
    } },
    { name = "The truth about Stratholme", map = 1423, steps = {
        { 5262, "The Truth Comes Crashing Down", 11039, "Duke Nicholas Zverenhoff", "the Scarlet Grand Crusader had been a dreadlord" },
        { 5263, "Above and Beyond", 11039, "Duke Nicholas Zverenhoff", "the head of Baron Rivendare from Stratholme" },
    } },
    { name = "The keepsake that made a lich mortal", map = 1423, steps = {
        { 5462, "The Keepsake of Remembrance", 11036, "Leonid Barthalomew", "told him what I’d learned of Ras Frostwhisper" },
        { 5463, "Menethil's Gift", nil, nil, "laid the Keepsake of Remembrance on the ground where Ras Frostwhisper became a lich", 329 },
        { 5464, "Menethil's Gift", 11036, "Leonid Barthalomew", "now bound to the soul of Ras Frostwhisper" },
        { 5465, "Soulbound Keepsake", 11286, "Magistrate Marduke", "showed the Soulbound Keepsake to Magistrate Marduke" },
        { 5466, "The Lich, Ras Frostwhisper", 11286, "Magistrate Marduke", "The Soulbound Keepsake made Ras Frostwhisper mortal again" },
    } },
    { name = "Scholomance’s key", map = 1420, steps = {
        { 5514, "Mold Rhymes With...", 5411, "Krinkle Goodsteel", "could make the mould for Scholomance’s key" },
        { 5511, "The Key to Scholomance", 10837, "Apothecary Dithers", "Apothecary Dithers gave me the Skeleton Key" },
    } },
    { name = "Imperial Plate plans", map = 1446, steps = {
        { 7652, "A Blue Light Bargain", 14567, "Derotain Mudsipper", "made a deal with Derotain Mudsipper in Gadgetzan" },
        { 7653, "Imperial Plate Belt", 14567, "Derotain Mudsipper", "twenty thorium bars for the Imperial Plate Belt plans" },
        { 7654, "Imperial Plate Boots", 14567, "Derotain Mudsipper", "forty thorium bars for the Imperial Plate Boots plans" },
        { 7655, "Imperial Plate Bracer", 14567, "Derotain Mudsipper", "twenty thorium bars for his Imperial Plate bracer plans" },
        { 7656, "Imperial Plate Chest", 14567, "Derotain Mudsipper", "Imperial Plate chestpiece cost me sixty thorium bars" },
        { 7657, "Imperial Plate Helm", 14567, "Derotain Mudsipper", "I traded fifty thorium bars for Derotain’s plans for the Imperial Plate Helm" },
        { 7658, "Imperial Plate Leggings", 14567, "Derotain Mudsipper", "sixty thorium bars for the Imperial Plate Leggings plans" },
        { 7659, "Imperial Plate Shoulders", 14567, "Derotain Mudsipper", "Derotain parted with his Imperial Plate Shoulders plans for twenty thorium bars" },
    } },
    { name = "Kilram’s axe plans", map = 1447, steps = {
        { 5306, "Snakestone of the Shadow Huntress", 11192, "Kilram", "He gave me the plans for Dawn’s Edge" },
    } },
    { name = "Seril’s sword plans", map = 1447, steps = {
        { 5307, "Corruption", 11193, "Seril Scourgebane", "He gave me the plans for a Blazing Rapier" },
    } },
    { name = "Unfired gauntlets from Blackrock Spire", map = 1452, steps = {
        { 5103, "Hot Fiery Death", 10637, "Malyfous Darkhammer", "I took the unfired gauntlets from Blackrock Spire to Malyfous Darkhammer in Everlook" },
    } },
    { name = "Aurel’s next move against the cult", map = 1451, steps = {
        { 8331, "Aurel Goldleaf", 15282, "Aurel Goldleaf", "the Abyssal Council was using the wind stones" },
    } },
    { name = "Knot and the Gordok king", map = 1444, steps = {
        { 5525, "Free Knot!", 14338, "Knot Thimblejack", "used a Gordok Shackle Key to free Knot Thimblejack", 429 },
        { 5528, "The Gordok Taste Test", 14322, "Stomper Kreeg", "gave me samples of his green grog and stout", 429 },
        { 7703, "Unfinished Gordok Business", 14325, "Captain Kromcrush", "I brought the Gauntlet of Gordok Might back to Captain Kromcrush", 429 },
    } },
    { name = "Xylem’s prismatic shell", map = 1447, steps = {
        { 9362, "Warlord Krellian", 8379, "Archmage Xylem", "I brought Archmage Xylem the prismatic shell from Warlord Krellian" },
        { 9364, "Fragmented Magic", 8379, "Archmage Xylem", "the essence of fifty clones, caught in the shell" },
    } },
    { name = "The search for Aeonas", map = 1453, steps = {
        { 79945, "Orders from the Grand Crusader", 5492, "Katherine the Pure", "a lead on what had happened to Aeonas" },
        { 79946, "A Brother In Need", 217996, "Aeonas", "He was still alive when I reached him", 189 },
        { 79963, "By The Light's Grace", 217996, "Aeonas", "I called on the Light to heal him", 189 },
        { 79970, "Aeonas the Vindicated", 218160, "Aeonas", "I met Aeonas at the Cathedral of Light in Stormwind" },
    } },
    { name = "The Frostwolf’s highest insignia", map = 1416, steps = {
        { 7167, "The Eye of Command", 13840, "Warmaster Laggrond", "the Frostwolf’s highest mark of service" },
    } },
    { name = "Duthorian’s gift", map = 1453, steps = {
        { 1661, "The Tome of Nobility", 6171, "Duthorian Rall", "Duthorian Rall taught me to summon a warhorse" },
    } },
    { name = "Betina’s gambit", map = 1423, steps = {
        { 5522, "Leonid Barthalomew", 11036, "Leonid Barthalomew", "took the frozen dragon eggs from Tinkee to Leonid" },
        { 5531, "Betina Bigglezink", 11035, "Betina Bigglezink", "I put the frozen dragon eggs in Betina Bigglezink’s care" },
        { 4771, "Dawn's Gambit", 11035, "Betina Bigglezink", "I set Dawn’s Gambit in Scholomance’s Viewing Room" },
    } },
    { name = "Goretooth’s orders for Blackrock Depths", map = 1418, steps = {
        { 4081, "KILL ON SIGHT: Dark Iron Dwarves", 9077, "Warlord Goretooth", "the first line of General Angerforge’s forces" },
        { 4082, "KILL ON SIGHT: High Ranking Dark Iron Officials", 9077, "Warlord Goretooth", "the Anvilrage medics, soldiers and officers named in his order" },
        { 4132, "Operation: Death to Angerforge", 9077, "Warlord Goretooth", "news that General Angerforge had fallen" },
    } },
    { name = "The Darkspear’s advanced supplies", map = 1413, steps = {
        { 98894, "Conflict at Darkspear Islands", 15350, "Horde Warbringer", "I left my Darkspear Islands Marks of Honor with a Horde Warbringer" },
        { 98912, "Darkspear's Advanced Care Package", nil, nil, "I claimed an advanced care package from the Darkspear Raiders" },
    } },
    { name = "The dormant flame", map = 1432, steps = {
        { 94449, "Call of Fire", 257597, "Bruegs Kindleborn", "I found Bruegs Kindleborn in Dun Morogh" },
        { 94465, "Call of Fire", 257808, "Braldir Ashmantle", "I brought the Torch of the Dormant Flame to Braldir Ashmantle" },
        { 94466, "Call of Fire", 257808, "Braldir Ashmantle", "I gave Braldir the fire tar and reagent pouch" },
        { 94467, "Call of Fire", nil, nil, "At the Brazier of the Dormant Flame, I offered the glowing ember" },
        { 94468, "Call of Fire", 257597, "Bruegs Kindleborn", "I brought Bruegs the Torch of the Eternal Flame" },
    } },
    { name = "Echo Ridge", map = 1429, steps = {
        { 15, "Investigate Echo Ridge", 197, "Marshal McBride", "after the fighting with the kobold workers" },
        { 21, "Skirmish at Echo Ridge", 197, "Marshal McBride", "the kobold labourers underground" },
    } },
    { name = "The lost guards", map = 1429, steps = {
        { 35, "Further Concerns", 261, "Guard Thomas", "Guard Thomas at the eastern bridge" },
        { 37, "Find the Lost Guards", nil, nil, "I found a half-eaten body while looking for Rolf and Malakai" },
        { 45, "Discover Rolf's Fate", nil, nil, "I found Rolf dead in the murloc camp" },
        { 71, "Report to Thomas", 261, "Guard Thomas", "I brought Rolf and Malakai’s medallions back to the bridge" },
        { 39, "Deliver Thomas' Report", 240, "Marshal Dughan", "I carried Thomas’s report back to Goldshire" },
    } },
    { name = "Crown of the Earth", map = 1438, steps = {
        { 921, "Crown of the Earth", 3514, "Tenaron Stormgrip", "the moonwell north of Aldrassil" },
        { 928, "Crown of the Earth", 3515, "Corithras Moonrage", "Tenaron’s partly filled vessel" },
        { 929, "Crown of the Earth", 3515, "Corithras Moonrage", "the water from Starbreeze" },
        { 933, "Crown of the Earth", 3515, "Corithras Moonrage", "water from the Pools of Arlithrien" },
        { 7383, "Crown of the Earth", 3515, "Corithras Moonrage", "water from the Oracle Glade" },
        { 935, "Crown of the Earth", 3516, "Arch Druid Fandral Staghelm", "the vessel of moonwell water to Fandral" },
        { 98046, "Crown of the Earth", 4092, "Lariia", "the drained vessel from Fandral to Lariia" },
        { 98065, "Crown of the Earth", 7999, "Tyrande Whisperwind", "the moonwell remnants to Tyrande" },
    } },
    { name = "An antidote for Rhinag", map = 1411, steps = {
        { 813, "Finding the Antidote", 3189, "Kor'ghan", "the venomtail sacs he needed to make an antidote for Rhinag" },
        { 812, "Need for a Cure", 3190, "Rhinag", "I got the antidote back to Rhinag" },
    } },
    { name = "The Field of Honor", map = 1411, steps = {
        { 96912, "Field of Honor: Week 1", 267525, "Wizzik", "after winning ten duels" },
        { 96913, "Field of Honor: Week 2", 267525, "Wizzik", "three Warsong Gulch battles" },
        { 96914, "Field of Honor: Week 3", 267525, "Wizzik", "twenty-five enemy fighters in Warsong Gulch" },
        { 96915, "Field of Honor: Week 4", 267525, "Wizzik", "three battles in Arathi Basin" },
    } },
    { name = "The rise of the machines", map = 1428, steps = {
        { 4061, "The Rise of the Machines", 9079, "Hierophant Theodora Mulvadania", "fractured elemental shards" },
        { 4062, "The Rise of the Machines", 2921, "Lotwil Veriatus", "Theodora’s shard sample to Lotwil" },
        { 4063, "The Rise of the Machines", 2921, "Lotwil Veriatus", "the head of Golem Lord Argelmach" },
    } },
    { name = "Lumina’s escape", map = 1421, steps = {
        { 91858, "Not So Secret Aid", 248840, "Trevan Rol", "the missing Earthen Ring travellers" },
        { 91859, "Missing Envoy", 259611, "Deathguard Baldren", "who had passed through the Sepulcher" },
        { 91860, "A Grim Fate", nil, nil, "charred remains on Fenris Isle" },
        { 91861, "One Survivor", 248755, "Lumina Windsinger", "I found Lumina Windsinger alive in Fenris Keep" },
        { 91862, "A Key to Freedom", 248755, "Lumina Windsinger", "I used the Fenris Isle key to free Lumina Windsinger" },
        { 96204, "Escape from Fenris Keep", 259620, "Lumina Windsinger", "I saw Lumina Windsinger safely out" },
    } },
    { name = "The dwarf water rite", map = 1432, steps = {
        { 94495, "Call of Water", 258203, "Hervdana Saegrund", "Hervdana Saegrund in the Wetlands" },
        { 94497, "Call of Water", 258203, "Hervdana Saegrund", "the brown waterskin" },
        { 94499, "Call of Water", 258203, "Hervdana Saegrund", "Hervdana’s red waterskin" },
        { 94500, "Call of Water", 258203, "Hervdana Saegrund", "the blue waterskin filled at Astranaar" },
        { 94501, "Call of Water", 258043, "Norric Lochthane", "the purest water to Norric" },
        { 94502, "Call of Water", nil, nil, "the cleansing of Stendel’s Pond" },
        { 94503, "Call of Water", 5895, "Minor Manifestation of Water", "the Minor Manifestation of Water in Westfall" },
        { 94505, "Call of Water", 258043, "Norric Lochthane", "the Shard of Water back to Norric" },
    } },
    { name = "Thotar’s taming lessons", map = 1411, steps = {
        { 6062, "Taming the Beast", 3171, "Thotar", "my lesson with a Dire Mottled Boar" },
        { 6083, "Taming the Beast", 3171, "Thotar", "after practising with a Surf Crawler" },
        { 6082, "Taming the Beast", 3171, "Thotar", "The Armored Scorpid was Thotar’s last lesson in taming" },
        { 6081, "Training the Beast", 3352, "Ormak Grimshot", "I found Ormak Grimshot in Orgrimmar" },
    } },
    { name = "The plagued dragonflight", map = 1422, steps = {
        { 5529, "Plagued Hatchlings", 11035, "Betina Bigglezink", "trying to breed its own dragonflight" },
        { 5582, "Healthy Dragon Scale", 11035, "Betina Bigglezink", "an unmarred scale from a plagued hatchling" },
    } },
    { name = "The rites of the Earthmother", map = 1412, steps = {
        { 752, "A Humble Task", 2991, "Greatmother Hawkwind", "I found Greatmother Hawkwind at the well" },
        { 753, "A Humble Task", 2981, "Chief Hawkwind", "I brought Chief Hawkwind a pitcher from the well" },
        { 755, "Rites of the Earthmother", 2982, "Seer Graytongue", "the first of the Earthmother’s three rites" },
        { 757, "Rite of Strength", 2981, "Chief Hawkwind", "the Bristleback belts from Brambleblade Ravine" },
        { 763, "Rites of the Earthmother", 2993, "Baine Bloodhoof", "I carried Hawkwind’s carved totem to Baine" },
    } },
    { name = "Brine’s waterskins", map = 1413, steps = {
        { 1529, "Call of Water", 5901, "Islen Waterseer", "I found Islen Waterseer at her fishing hut" },
        { 1530, "Call of Water", 5899, "Brine", "Islen sent me to Brine in the Southern Barrens" },
        { 1535, "Call of Water", 5899, "Brine", "the brown waterskin filled at the pond" },
        { 1536, "Call of Water", 5899, "Brine", "the red waterskin filled at the well in Tarren Mill" },
        { 1534, "Call of Water", 5899, "Brine", "the blue waterskin filled at the fountain in the Ruins of Stardust" },
        { 220, "Call of Water", 5901, "Islen Waterseer", "I brought the Vial of Purest Water to Islen Waterseer" },
    } },
    { name = "Nuara’s unstable motes", map = 1412, steps = {
        { 98477, "Unstable Magic", 272633, "Nuara Tremorhoof", "the motes from the Elemental Attractor" },
        { 98476, "More Unstable Magic", 272633, "Nuara Tremorhoof", "more motes of unstable magic for the Earthen Ring’s study" },
    } },
    { name = "Dogran’s pendant", map = 1413, steps = {
        { 1509, "News of Dogran", 3464, "Gazrog", "I went to Gazrog at the Crossroads for news of Dogran" },
        { 1510, "News of Dogran", 4197, "Ken'zigla", "I found Ken’zigla at Malaka’jin" },
        { 1511, "Ken'zigla's Draught", 5911, "Grunt Logmar", "I brought Ken’zigla’s draught to Grunt Logmar" },
        { 1515, "Dogran's Captivity", 5908, "Grunt Dogran", "I got Ken’zigla’s draught to Dogran in the quilboar camp" },
        { 1512, "Love's Gift", 5875, "Gan'rul Bloodeye", "I brought Dogran’s dirt-caked pendant back to Gan’rul" },
        { 1513, "The Binding", 5875, "Gan'rul Bloodeye", "I returned Dogran’s pendant to Gan’rul after the summoning trial" },
    } },
    { name = "Daphne and Jordan", map = 1436, steps = {
        { 1650, "The Tome of Valor", 6182, "Daphne Stilwell", "I found Daphne Stilwell at her house overlooking the Westfall shore" },
        { 1651, "The Tome of Valor", 6182, "Daphne Stilwell", "We’d both come through the fighting alive" },
        { 1652, "The Tome of Valor", 6171, "Duthorian Rall", "I took word to Duthorian in Stormwind that Daphne was safe" },
        { 1653, "The Test of Righteousness", 6181, "Jordan Stilwell", "I carried word of Daphne’s safety to Jordan Stilwell" },
        { 1654, "The Test of Righteousness", 6181, "Jordan Stilwell", "the refined ore, his smithing hammer and a Kor Gem" },
        { 1806, "The Test of Righteousness", 6181, "Jordan Stilwell", "I waited at the forge while Jordan finished Verigan’s Fist" },
    } },
    { name = "Moira’s answer to Thrall", map = 1447, steps = {
        { 3981, "Commander Gor'shak", 9020, "Commander Gor'shak", "I found Commander Gor’shak in the prison beneath Blackrock Mountain" },
        { 3982, "What Is Going On?", nil, nil, "I helped hold off the guards at Gor’shak’s cell", 230 },
        { 4001, "What Is Going On?", 4949, "Thrall", "I carried Kharan Mighthammer’s account of Princess Moira" },
        { 4002, "The Eastern Kingdom", 4949, "Thrall", "I heard out Thrall’s plan for getting Princess Moira" },
        { 4003, "The Royal Rescue", nil, nil, "I spoke to Princess Moira after Emperor Dagran Thaurissan fell", 230 },
        { 4004, "The Princess Saved?", 4949, "Thrall", "I carried Moira’s answer back to Thrall in Orgrimmar" },
    } },
    { name = "Danitha’s charger trial", map = 1420, steps = {
        { 97182, "An Offering of Vengeance", nil, nil, "the spirit Tendris Warpwood had kept prisoner", 429 },
        { 97183, "Blessed Arcanite Barding", 246378, "Danitha Morr", "I brought Danitha the arcanite barding" },
        { 97184, "The Divination Scryer", 246378, "Danitha Morr", "the last things she needed for the Divination Scryer" },
        { 97185, "Justice and Retribution", nil, nil, "I learnt to summon a Forsaken Charger", 289 },
    } },
    { name = "Coleman’s heirlooms", map = 1420, steps = {
        { 1821, "Agamand Heirlooms", 1500, "Coleman Farthing", "I brought Coleman the Agamands’ axe, sword, mace and dagger" },
        { 1822, "Heirloom Weapon", 1500, "Coleman Farthing", "He let me choose one to carry" },
    } },
    { name = "Getting Rinling’s stall ready", map = 1429, steps = {
        { 7897, "Mechanical Repair Kits", 14841, "Rinling", "mechanical repair kits he needed to put his booth in order" },
        { 7896, "Green Fireworks", 14841, "Rinling", "the green fireworks for the opening of his booth" },
    } },
    { name = "Calling a dreadsteed from Xoroth", map = 1428, steps = {
        { 7562, "Mor'zul Bloodbringer", 14436, "Mor'zul Bloodbringer", "I found Mor’zul Bloodbringer at the Altar of Storms" },
        { 7563, "Rage of Blood", 14436, "Mor'zul Bloodbringer", "the blood from the owlbeasts of Winterspring" },
        { 7564, "Wildeyes", 14437, "Gorzeeki Wildeyes", "He could turn the blood into ink for the summoning glyphs" },
        { 7623, "Lord Banehollow", 9516, "Lord Banehollow", "Gorzeeki’s potion got me through Jaedenar" },
        { 7624, "Ulathek the Traitor", 9516, "Lord Banehollow", "I laid Ulathek’s heart before Lord Banehollow" },
        { 7625, "Xorothian Stardust", 14437, "Gorzeeki Wildeyes", "I bought Xorothian Stardust from Ur’dan" },
        { 7629, "Imp Delivery", 14437, "Gorzeeki Wildeyes", "I took the imp in its jar to the Scholomance laboratory" },
        { 7630, "Arcanite", 14437, "Gorzeeki Wildeyes", "I brought Gorzeeki the arcanite for a black lodestone" },
        { 7631, "Dreadsteed of Xoroth", nil, nil, "I bound the Dreadsteed’s spirit", 429 },
    } },
}

local show = StaticPopup_Show
StaticPopup_Show = function(...)
    local dialog = show(...)
    dialog.EditBox = {
        SetMultiLine = function() end,
        SetText = function(self, value) self.text = value end,
        SetFocus = function() end,
        HighlightText = function() end,
    }
    return dialog
end

local current
local build = "71139"
_G.GetBuildInfo = function() return "1.60.1", build, "", 16001 end
_G.GetQuestID = function() return current and current[1] end
C_QuestLog = setmetatable({
    GetTitleForQuestID = function(id)
        if current and current[1] == id then return current[2] end
    end,
}, { __index = C_QuestLog })

local function HandIn(step, npcID, at)
    current, mock.now = step, at
    mock.SetUnit("questnpc", npcID and { name = { step[4] },
        guid = ("Creature-0-0-0-0-%d-00000001"):format(npcID), isPlayer = false })
    mock.fire("QUEST_COMPLETE")
    mock.fire("QUEST_TURNED_IN", step[1], 50, 0)
    local record = journey.questEpisodes[#journey.questEpisodes]
    Eq(record.questID, step[1], "the quest event records the exact hand-in")
    Eq(record.handInNpcID, npcID, "the completion dialog records the recipient")
end

local function Start(map)
    local at = ns.DayStart(mock.now) + T.DAY + 36000
    mock.now, mock.mapID, mock.position = at, map, { x = 0.48, y = 0.43 }
    local ranges = ns.Sittings.List(journey)
    ranges[#ranges + 1] = { from = at, to = at + 900, id = ns.NewJourneyID(), entryID = ns.NewJourneyID() }
    journey.sittings = ns.Sittings.Lines(ranges)
    journey.segments[#journey.segments + 1] = { kind = "stop", from = at, to = at + 900, seconds = 900,
        mapID = map, x = 0.48, y = 0.43, r = 20, levelFrom = 8, levelTo = 8 }
    return at
end

local function Copy(at)
    mock.now = at + 900 + ns.Sittings.GAP + 121
    Diary.BookText.Settle(mock.now)
    ns.UI.ShowJournal(nil, "journey")
    ns.UI.RefreshJourneyPage(false)
    Check(Diary.OpenOutingAt(at + 899), "the outing opens in the dated diary after the hand-ins")
    local page = ns.UI.JourneyPage()
    local action = assert(Diary.OutingCopyItem(page, page.recap.entries[page.open]))
    action.action()
    return assert(mock.popups[#mock.popups].EditBox.text)
end

for _, chain in ipairs(chains) do
    T.Section(chain.name)
    local at = Start(chain.map)
    for index, step in ipairs(chain.steps) do
        mock.inInstance, mock.instanceID = step[6] ~= nil, step[6]
        HandIn(step, step[3], at + index * 75)
    end
    mock.inInstance, mock.instanceID = nil, nil
    local output = Copy(at)
    local previous = 0
    for _, step in ipairs(chain.steps) do
        local first, last = output:find(step[5], 1, true)
        Check(first and first > previous and not output:find(step[5], last + 1, true),
            step[2] .. " appears once in story order: " .. output)
        previous = last
    end
end

T.Section("a hand-in must match the verified evidence")
local milly = chains[1].steps[2]
for _, observed in ipairs({ { "71140", milly[3] }, { "71139", 197 } }) do
    local at = Start(1429)
    build = observed[1]
    HandIn(milly, observed[2], at + 40)
    local output = Copy(at)
    Check(not output:find(milly[5], 1, true) and output:find(milly[2], 1, true),
        "a build or recipient mismatch uses the recorded quest without the tailored passage")
end

T.Section("the care package reward window cannot write a hand-in")
local previewAt = Start(1413)
current, mock.now = { 98910, "Darkspear's Basic Care Package" }, previewAt + 40
mock.SetUnit("questnpc", nil)
local questRecordCount = #journey.questEpisodes
mock.fire("QUEST_COMPLETE")
Eq(#journey.questEpisodes, questRecordCount, "a reward preview adds no recorded hand-in")
Check(not Copy(previewAt):find("I claimed their basic care package", 1, true),
    "the diary waits for the server’s successful hand-in event")

T.Section("another recipient cannot stand in for Impsy")
local wrongRecipientAt = Start(1448)
HandIn({ 8422, "Trolls of a Feather", 14469, "Niby the Almighty" }, 14469, wrongRecipientAt + 40)
local otherRecipient = Copy(wrongRecipientAt)
Check(otherRecipient:find("Trolls of a Feather", 1, true) and not otherRecipient:find("voodoo feathers", 1, true),
    "a hand-in to another recipient keeps the generic quest wording")

T.Section("exact recorded hand-ins can use the enabled research manuscripts")
local stormpikeAt = Start(1416)
HandIn({ 7172, "The Eye of Command", 13841, "Lieutenant Haggerdin" }, 13841, stormpikeAt + 40)
Check(Copy(stormpikeAt):find("the Stormpike Guard’s highest badge", 1, true),
    "the exact Stormpike hand-in uses its own tailored passage")

for _, example in ipairs({
    { 5305, "laid the Crimson Hammersmith’s apron before Lilith" },
    { 8869, "carried the Crimson Hammersmith’s apron out of the Scarlet Bastion" },
}) do
    local at = Start(1447)
    HandIn({ example[1], "Sweet Serenity" }, nil, at + 40)
    local output = Copy(at)
    Check(output:find(example[2], 1, true), "each hammer quest identifies its own story by ID: " .. output)
end

T.Section("newly enabled hand-ins read together in diary order")
local chapelAt = Start(1423)
HandIn({ 9141, "They Call Me the Rooster" }, nil, chapelAt + 40)
HandIn({ 9142, "Craftsman's Writ" }, nil, chapelAt + 80)
local chapel = Copy(chapelAt)
local introduction = chapel:find("before taking on his supply work", 1, true)
local writ = chapel:find("to get a craftsman’s writ from Dispatch Commander Metz", 1, true)
Check(introduction and writ and introduction < writ, "the commission and writ read in order: " .. chapel)

T.Section("an enabled manuscript still needs the actual build-71139 hand-in")
local elder = { 8719, "Bladesing the Elder", 15599, "Elder Bladesing" }
local preview = Start(1451)
current, mock.now = elder, preview + 40
mock.SetUnit("questnpc", nil)
mock.fire("QUEST_COMPLETE")
Check(not Copy(preview):find("I found Elder Bladesing", 1, true), "a reward preview adds no elder story")
local otherBuild = Start(1451)
build = "71140"
HandIn(elder, elder[3], otherBuild + 40)
local otherBuildCopy = Copy(otherBuild)
Check(otherBuildCopy:find(elder[2], 1, true) and not otherBuildCopy:find("I found Elder Bladesing", 1, true),
    "a hand-in on another build keeps the generic wording: " .. otherBuildCopy)
build = "71139"

T.Section("the first and repeat Gordok suits use their own hand-ins")
for _, example in ipairs({
    { 5518, "an ogre suit to fool Captain Kromcrush", "for another suit" },
    { 5519, "for another suit", "to fool Captain Kromcrush" },
}) do
    local suitAt = Start(1444)
    mock.inInstance, mock.instanceID = true, 429
    HandIn({ example[1], "The Gordok Ogre Suit" }, nil, suitAt + 40)
    mock.inInstance, mock.instanceID = nil, nil
    local output = Copy(suitAt)
    Check(output:find(example[2], 1, true) and not output:find(example[3], 1, true),
        "each suit has a distinct passage: " .. output)
end

T.Section("a joint hand-in keeps the tailored passage and credits the other adventurer")
local at = Start(1429)
build = "71139"
HandIn(milly, milly[3], at + 40)
local record = journey.questEpisodes[#journey.questEpisodes]
local companion = T.F.FRIEND.guid
ns.Characters.Observe(companion, { first = "Bram", surname = "Redfen" })
ns.Diary.Add(companion)
ns.ChapterEvidence.Append(journey, { kind = "partyQuestHandIn", me = ns.ownGUID, guid = companion,
    questID = record.questID, cycle = record.cycle, title = record.title, t = record.t,
    joint = true, nearby = true, peerAt = record.t, mapID = record.mapID }, ns.Journey.Spot())
local joint = Copy(at)
Check(joint:find(milly[5], 1, true) and joint:find("Bram Redfen and I handed in", 1, true),
    "the joint entry contains both the quest story and the other adventurer’s hand-in: " .. joint)

T.Section("both observed herbalism trainers can anchor the same story")
for _, trainer in ipairs({ 254345, 257021 }) do
    at = Start(1438)
    HandIn({ 97968, "Camping 101: Herbalism", trainer, "Herbalism trainer" }, trainer, at + 40)
    local herbalism = Copy(at)
    Check(herbalism:find("making an incense candle for camp", 1, true), "the alternate trainer keeps the quest-specific words")
end

T.Section("every published quest has a readable passage after a matching event")
local questIDs = {}
local catalog = assert(ns.QuestPassages.Catalog())
for questID in pairs(catalog.passages) do questIDs[#questIDs + 1] = questID end
table.sort(questIDs)
at = Start(1429)
mock.zone, mock.subZone = "Elwynn Forest", "Northshire Valley"
mock.mapNames[1429] = mock.zone
for index, questID in ipairs(questIDs) do
    local data = catalog.quests[questID]
    local passage = catalog.passages[questID][1]
    local npcID, instanceID
    for _, fact in ipairs(passage.required or {}) do
        if fact.fact == "hand_in_npc" then npcID = fact.value end
        if fact.fact == "hand_in_instance" then instanceID = fact.value end
    end
    mock.inInstance, mock.instanceID = instanceID ~= nil, instanceID
    HandIn({ questID, data.title, npcID, "Recorded recipient" }, npcID, at + index)
    local observed = journey.questEpisodes[#journey.questEpisodes]
    local selected = ns.QuestPassages.Select(ns.ownGUID, observed)
    Eq(selected, passage, "matching recorded hand-in selects the published passage for quest " .. questID)
end
mock.inInstance, mock.instanceID = nil, nil
