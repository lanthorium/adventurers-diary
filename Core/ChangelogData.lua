-- The in-game changelog (Settings > About > Changelog,
-- UI/Settings/Sections/Changelog.lua): the newest releases of CHANGELOG.md.
-- Written by Dev/changelog.lua; do not edit by hand. Run it again after
-- CHANGELOG.md changes (tests/changelog.lua fails until you do).

local addonName, ns = ...

ns.Changelog = {
    {
        version = "1.0.0",
        summary = "Adventurers Diary begins its own release series. _Your Diary_ now records more of the work you do when you go out to gather or craft.",
        groups = {
            { heading = "Shiny new Things", entries = {
                { text = "_Your Diary_ tells more of your gathering trips and crafting work" },
            } },
            { heading = "Changes", entries = {
                { text = "The addon is now called Adventurers Diary" },
            } },
        },
    },
    {
        version = "4.3.0",
        summary = "This Update gives _Your Diary_ a page for Arathi Basin matches and more room for your own notes. Each day's outings tell a clearer story of where you went and who was there.",
        groups = {
            { heading = "Shiny new Things", entries = {
                { text = "_Your Diary_ maps Arathi Basin fights, deaths and base changes", sub = { { text = "Open your current match straight from _Your Diary_" } } },
                { text = "Pin your own dungeon notes to bosses" },
                { text = "Promote a note to a card in _Your Diary_" },
                { text = "Choose when grouping or repeated trades add someone to _People_" },
                { text = "_Your Diary_ remembers seeing gear that matches something you made and gave away" },
                { text = "_Your Diary_ remembers your first stop at recognised landmarks" },
                { text = "Landmark returns can recall a drink shared there on an earlier outing" },
                { text = "_Your Diary_ remembers learning Unending Breath and casting it before a dive" },
                { text = "_Your Diary_ remembers casting Unending Breath on someone else" },
                { text = "Dives and downpours can set the scene in _Your Diary_" },
                { text = "_Your Diary_ can remember turning in quests for the Darkmoon Faire" },
                { text = "_Your Diary_ records auction sales and highlights sales above market estimates" },
                { text = "_Your Diary_ remembers rare sightings, nearby duels and moments you mark" },
                { text = "_Your Diary_ remembers announcements heard nearby and news from farther afield" },
                { text = "_Creatures_ remembers enemies, encounters and the loot you saw drop" },
                { text = "_People_ finds companions by traded items, dungeons and class" },
                { text = "Dungeon rosters link back to an earlier run together" },
                { text = "_Your Diary_ names people you ink in and meet again" },
                { text = "_Your Diary_ tells each day through its outings" },
                { text = "Familiar places link to earlier pages in _Your Diary_" },
                { text = "Write notes, keep memories and find old outings in _Your Diary_" },
                { text = "_Your Diary_ remembers fights that grew in waves or after creatures tried to flee" },
                { text = "_Your Diary_ remembers long pursuits and hard-won retreats" },
                { text = "_Your Diary_ remembers resurrections and consequential help in fights" },
                { text = "_Your Diary_ and _People_ remember drinks shared during a rest" },
                { text = "_Your Diary_ remembers returned gestures, shared laughter, dances and cheers" },
                { text = "_Your Diary_ remembers company on the road, in the air and aboard ferries" },
                { text = "_Your Diary_ remembers nearby party members' quest hand-ins when both players opt in" },
                { text = "Mark a moment in _Your Diary_ and add a note later" },
            } },
            { heading = "Changes", entries = {
                { text = "Chapter choices stay in place while you decide what to show" },
                { text = "_Your Diary_ and _Together Diary_ tell memorable moments in the adventurer’s voice" },
                { text = "_Your Diary_ tells fights, finds and turn-ins in the order they happened" },
                { text = "_Your Diary_ links related moments within an outing and across chapters" },
                { text = "Every observed death stays in Details, with its cause and recovery when known" },
                { text = "_Your Diary_ can connect an outdoor death to finishing the interrupted quest objective" },
                { text = "Add your own words to a recorded fight, death or shared moment" },
                { text = "_Your Diary_ and _People_ open with milestones and turning points" },
                { text = "_Your Diary_ connects entries when companions continue alongside you" },
                { text = "_Your Diary_ names companions in more outing stories" },
                { text = "_Your Diary_ remembers who regrouped for a quest hand-in and who received it" },
            } },
            { heading = "Fixes", entries = {
                { text = "_Your Diary_ recognises Dalaran as a capital city" },
                { text = "Dungeon outcomes are recorded even when the loot list fills" },
                { text = "Fixed a loading error in merchant recording" },
                { text = "Map trails keep their turns and reach the edge of cropped maps" },
                { text = "_Your Diary_ keeps routine bandaging in outing details" },
                { text = "_Your Diary_ tells an arrival at the same stop once" },
                { text = "Dangerous pull stories in _Your Diary_ name the fight already underway" },
                { text = "The diary now remembers group members more reliably" },
                { text = "Renamed characters keep their full names without false name changes" },
                { text = "_Your Diary_ no longer calls a few minutes' stop a long stay" },
                { text = "_Your Diary_ now tells the outing shown on its maps" },
                { text = "_Witnesses_ distinguish sustained watching from confirmed help during fights" },
                { text = "_People_ keeps ambiguous names separate and forgets their match references" },
                { text = "_Your Diary_ excludes quest items everyone loots from drop-luck estimates" },
            } },
        },
    },
    {
        version = "4.2.4",
        summary = "This update brings support for Traditional Chinese.",
        groups = {
            { heading = "Shiny new Things", entries = {
                { text = "Added Traditional Chinese support" },
            } },
        },
    },
    {
        version = "4.2.3",
        summary = "A small Update: new gear and more of the diary's wording now read in your language.",
        groups = {
            { heading = "Fixes", entries = {
                { text = "Missing translations added to all languages", thanks = "CarnVanBeck" },
            } },
        },
    },
    {
        version = "4.2.2",
        summary = "This small update brings improvements to the PvP labels in _Your Diary_.",
        groups = {
            { heading = "Changes", entries = {
                { text = "PvP labels in _Your Diary_ now show the opponents level, class and race, or, if they are in your Diary, their name." },
                { text = "Improved the design of the PvP labels in _Your Diary_." },
            } },
            { heading = "Fixes", entries = {
                { text = "Quest drops are now only judged on looted items. Items that come from trading and mails are ignored for lucky / unlucky cards." },
            } },
        },
    },
}
