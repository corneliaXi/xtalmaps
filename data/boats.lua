-- Scheduled boats and airships: from, to (dock positions), and what may be required.
local S, A = 'Boat', 'Airship';
local PERMIT, PASS, KAZHAM = 'Aht Urhgan boarding permit', 'airship pass', 'Kazham airship pass';
return {
    { S, 248, 249 }, { S, 249, 248 },
    { S, 249, 50, PERMIT }, { S, 50, 249 },
    { S, 50, 53 }, { S, 53, 50 },
    { A, 232, 246, PASS }, { A, 246, 232, PASS },
    { A, 236, 246, PASS }, { A, 246, 236, PASS },
    { A, 240, 246, PASS }, { A, 246, 240, PASS },
    { A, 250, 246, KAZHAM }, { A, 246, 250, KAZHAM },
};
