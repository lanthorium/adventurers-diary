-- SPDX-License-Identifier: GPL-3.0-or-later
-- Reference preview fixtures are synthetic and never written into diary history.
local _, ns = ...
local function Point(x, y, weight) return { x = x, y = y, w = weight } end
ns.Cartography.Fixtures = {
    crowded = {
        Point(162, 118, 5), Point(169, 156, 10), Point(170, 193, 4),
        Point(260, 220, 9), Point(281, 295, 5), Point(358, 242, 17),
        Point(377, 278, 9), Point(436, 148, 7), Point(453, 219, 12),
        Point(484, 186, 4), Point(521, 233, 6), Point(517, 280, 13),
        Point(558, 271, 8), Point(397, 324, 7), Point(442, 308, 16),
        Point(447, 344, 35), Point(460, 345, 18), Point(485, 314, 8),
        Point(419, 377, 8), Point(286, 356, 4), Point(329, 354, 8),
        Point(324, 389, 21), Point(366, 388, 13), Point(586, 127, 4),
        Point(554, 178, 6), Point(497, 406, 6), Point(326, 86, 2),
    },
}
