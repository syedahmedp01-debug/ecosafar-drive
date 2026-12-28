// ---------------------------------------------------------------- the words: settings, answers, warnings, faults
// o: value -> [code on the inverter's screen, name, what it does]. u: unit. care: asks once more. off: name of the special value.
const YES = {0: ['', 'Off'], 1: ['', 'On']};
const GROUPS = [
  ['power', 'Power', 'Who runs the home and who charges the battery'],
  ['charge', 'Charging', 'Battery type, voltages and currents'],
  ['limits', 'Battery limits', 'When to move between battery and grid'],
  ['second', 'Second output', 'The separate output for heavy or less important loads'],
  ['equal', 'Equalizing', 'Only for lead-acid batteries with water'],
  ['ac', 'Input and output', 'Voltage, frequency and protection'],
  ['screen', 'Screen, sound and lights', ''],
  ['records', 'Records', '']
];
const LEVELS = {0: ['', 'Low'], 1: ['', 'Normal'], 2: ['', 'High']};
const SET = {
  output: {g: 'power', n: 'Which source runs the home', t: 'Home runs on', h: 'The most important setting. It decides your bill and how full the battery is when the grid goes.', o: {
    0: ['USB', 'Grid first', 'The grid runs the home. Solar and battery step in when the grid is off. The battery stays full for load shedding.'],
    1: ['SUB', 'Solar first, then grid', 'Solar runs the home and the grid adds what is missing. The battery waits for load shedding.'],
    2: ['SBU', 'Solar, battery, then grid', 'Solar first, then the battery. The grid comes in only when the battery falls to program 12. Lowest bill, but the battery works every day.'],
    3: ['SUF', 'Solar and grid together', 'Solar and grid share the load, with the grid leading.']}},
  charger: {g: 'power', n: 'What charges the battery', t: 'Battery charges from', h: 'While the inverter runs on battery, only solar can charge.', o: {
    0: ['CUT', 'Grid first', 'The grid charges. Solar charges only when the grid is off.'],
    1: ['CSO', 'Solar first', 'The grid charges only when there is no solar.'],
    2: ['SNU', 'Solar and grid together', 'Fastest charging. Uses units from the grid.'],
    3: ['OSO', 'Only solar', 'The grid never charges the battery.']}},
  solarFirst: {g: 'power', n: 'Where solar power goes first', o: {0: ['BLU', 'Battery, then home', 'Fills the battery first.'], 1: ['LBU', 'Home, then battery', 'Runs the home first and charges with what is left.']}},
  solarBalance: {g: 'power', n: 'Solar runs the home while it charges', h: 'On: the panels may give as much as home and battery take together. Off: never more than the battery takes.', o: YES},
  sellToGrid: {g: 'power', n: 'Send extra solar to the grid', h: 'Only with net metering and the permission of your electricity company.', care: 1, o: YES},
  gridChargeFrom: {g: 'power', n: 'Grid may charge from'}, gridChargeTo: {g: 'power', n: 'Grid may charge until', h: 'The same time in both means all day.'},
  gridLoadFrom: {g: 'power', n: 'Grid may run the home from'}, gridLoadTo: {g: 'power', n: 'Grid may run the home until', h: 'The same time in both means all day.'},
  powerSave: {g: 'power', n: 'Power saving', h: 'Switches the output off while almost nothing is used. Small loads like chargers may not start.', o: YES},
  logic: {g: 'power', n: 'Operating logic', o: {0: ['', 'Automatic'], 1: ['', 'Online'], 2: ['', 'ECO']}},

  battType: {g: 'charge', n: 'Battery type', care: 1, h: 'Sets the charging voltages for your battery. A wrong type can damage it. Look at the label of the battery.', o: {
    0: ['AGM', 'Sealed lead-acid', 'AGM or gel, no water to fill.'],
    1: ['FLD', 'Lead-acid with water', 'Tubular batteries that need water.'],
    2: ['USE', 'Own values', 'You set programs 26, 27 and 29 yourself. Usual for lithium without a data cable.'],
    3: ['PYL', 'Pylontech', 'Lithium with a data cable.'], 4: ['SH', 'Shinheung', ''], 5: ['WEC', 'WECO', 'Lithium with a data cable.'], 6: ['SOL', 'Soltaro', 'Lithium with a data cable.'], 7: ['BAK', 'BAK', ''],
    8: ['LIb', 'Lithium with data cable', 'Any battery that speaks the Lib protocol.'], 9: ['LIC', 'Other lithium', 'Ask the battery seller first.'],
    21: ['LI1', 'Lithium 1', ''], 22: ['LI2', 'Lithium 2', ''], 23: ['LI3', 'Lithium 3', ''], 24: ['LI4', 'Lithium 4', '']}},
  maxCharge: {g: 'charge', n: 'Highest charging current', t: 'Charging current up to', u: 'A', h: 'Solar and grid together. Stay within the limit printed on the battery.', care: 1},
  maxGridCharge: {g: 'charge', n: 'Highest charging current from the grid', t: 'Grid charging up to', u: 'A', h: 'Lower it when the grid line or a generator is weak.'},
  bulkV: {g: 'charge', n: 'Bulk voltage (C.V.)', u: 'V', care: 1, h: 'The voltage the battery is charged up to. Can be changed when program 05 is "Own values".'},
  floatV: {g: 'charge', n: 'Float voltage', u: 'V', care: 1, h: 'Keeps a full battery full. Never above the bulk voltage.'},
  bulkMin: {g: 'charge', n: 'Time at bulk voltage', u: 'min', off: 'Automatic'},
  battHighV: {g: 'charge', n: 'Battery voltage too high at', u: 'V', care: 1, h: 'The inverter stops above this voltage.'},
  maxDischarge: {g: 'charge', n: 'Highest discharge current', u: 'A', off: 'No limit', h: 'Above this the inverter moves to the grid, or switches off for 5 minutes when there is no grid.'},

  toGridV: {g: 'limits', n: 'Back to the grid at', u: 'V', h: 'With SBU the home moves to the grid when the battery falls to this voltage.'},
  toBattV: {g: 'limits', n: 'Back to the battery at', u: 'V', off: 'When full', h: 'With SBU the home returns to the battery when it has charged up to this voltage.'},
  cutoffV: {g: 'limits', n: 'Switch off at', u: 'V', care: 1, h: 'The last protection for the battery: the inverter stops here. Can be changed when program 05 is "Own values".'},
  toGridPct: {g: 'limits', n: 'Back to the grid at', u: '%', h: 'With SBU the home moves to the grid when the battery falls to this level.'},
  toBattPct: {g: 'limits', n: 'Back to the battery at', u: '%', h: 'With SBU the home returns to the battery when it has charged up to this level.'},
  cutoffPct: {g: 'limits', n: 'Switch off at', u: '%', care: 1, h: 'The last protection for the battery: the inverter stops here.'},

  second: {g: 'second', n: 'Second output', t: 'Second output', h: 'Switches the L2 output on or off now.', o: YES},
  secondAuto: {g: 'second', n: 'Let the inverter switch it', act: 'Switch by itself again', h: 'The second output follows the rules below again, after it was switched by hand.'},
  secondV: {g: 'second', n: 'Second output off at', u: 'V', h: 'Below this battery voltage the second output goes off, so the rest runs longer.'},
  secondPct: {g: 'second', n: 'Second output off at', u: '%', h: 'Below this battery level the second output goes off, so the rest runs longer.'},
  secondMin: {g: 'second', n: 'Second output on battery for', u: 'min', off: 'No limit', h: 'After this time on battery the second output goes off.'},
  secondFrom: {g: 'second', n: 'Second output on from', u: 'h'}, secondTo: {g: 'second', n: 'Second output on until', u: 'h', h: 'The hour named here is still on.'},

  equalize: {g: 'equal', n: 'Equalizing', care: 1, h: 'A strong charge now and then that evens out the cells of a lead-acid battery with water. Keep it off for lithium and sealed batteries.', o: YES},
  equalizeV: {g: 'equal', n: 'Equalizing voltage', u: 'V', care: 1},
  equalizeMin: {g: 'equal', n: 'Equalizing time', u: 'min'},
  equalizeMax: {g: 'equal', n: 'Give up after', u: 'min', h: 'Stops when the voltage is not reached in this time.'},
  equalizeDays: {g: 'equal', n: 'Repeat every', u: 'days'},
  equalizeNow: {g: 'equal', n: 'Equalize now', care: 1, h: 'Starts or stops it at once. Equalizing must be on.', o: YES},

  inputRange: {g: 'ac', n: 'Grid voltage it accepts', o: {0: ['APL', '90 to 280 V', 'Stays on a weak grid. Right for most homes.'], 1: ['UPS', '170 to 280 V', 'Moves to battery sooner. Right for computers.']}},
  outV: {g: 'ac', n: 'Output voltage', u: 'V', care: 1}, outHz: {g: 'ac', n: 'Output frequency', u: 'Hz', care: 1, h: 'Homes in Pakistan use 50 Hz.'},
  bypass: {g: 'ac', n: 'Grid helps on overload', h: 'On battery, too much load moves the home to the grid instead of switching it off.', o: YES},
  restartLoad: {g: 'ac', n: 'Restart after overload', h: 'Starts again by itself after an overload switched it off.', o: YES},
  restartHot: {g: 'ac', n: 'Restart after overheating', h: 'Starts again by itself once it has cooled down.', o: YES},
  autoOutput: {g: 'ac', n: 'Output on when the grid comes', o: YES},
  outMode: {g: 'ac', n: 'Several inverters together', care: 1, h: 'Only for inverters joined by a parallel cable, and only in standby. The wrong choice stops the output.', o: {
    0: ['SIG', 'One inverter'], 1: ['PAL', 'Parallel on one phase'], 2: ['3P1', 'Three phases, this is L1'], 3: ['3P2', 'Three phases, this is L2'], 4: ['3P3', 'Three phases, this is L3']}},
  solarOk: {g: 'ac', n: 'Solar counts as there when', o: {0: ['', 'one inverter has sun'], 1: ['', 'all inverters have sun']}},

  buzzer: {g: 'screen', n: 'Beeper', o: YES},
  buzzerMode: {g: 'screen', n: 'Beeper', o: {0: ['', 'Silent'], 1: ['', 'Source change, warning, fault'], 2: ['', 'Warning and fault'], 3: ['', 'Only fault']}},
  sourceBeep: {g: 'screen', n: 'Beep when grid or solar goes', o: YES},
  backlight: {g: 'screen', n: 'Screen light', o: YES},
  screenHome: {g: 'screen', n: 'Screen goes back to its first page', o: YES},
  led: {g: 'screen', n: 'Coloured lights', o: YES},
  ledBright: {g: 'screen', n: 'Brightness of the lights', o: Object.assign({5: ['', 'Normal'], 9: ['', 'High']}, LEVELS)},
  ledSpeed: {g: 'screen', n: 'Speed of the lights', o: LEVELS},
  ledEffect: {g: 'screen', n: 'Effect of the lights', o: {0: ['', 'Growing and shrinking'], 1: ['', 'Turning wheel'], 2: ['', 'Chasing'], 3: ['', 'Steady'], 10: ['', 'Breathing'], 11: ['', 'Flashing'], 12: ['', 'Steady'], 13: ['', 'Scrolling']}},
  ledShows: {g: 'screen', n: 'The lights show', o: {0: ['', 'Solar power'], 1: ['', 'Battery level'], 2: ['', 'Load'], 3: ['', 'Which source is used'], 4: ['', 'Battery charging or giving']}},

  faultLog: {g: 'records', n: 'Remember fault codes', o: YES},
  logMin: {g: 'records', n: 'Log a line every', u: 'min', h: 'The log inside the inverter, for a USB stick. This app keeps its own history.'},
  clearLog: {g: 'records', n: 'Erase the inverter\'s log', act: 'Erase the log', care: 1, h: 'Only the log inside the inverter. The history in this app stays.'},
  clearEnergy: {g: 'records', n: 'Set the inverter\'s energy counters to 0', act: 'Set to 0', care: 1, h: 'Only the counters inside the inverter. The history in this app stays.'},
  factory: {g: 'records', n: 'Factory settings', act: 'Back to factory settings', care: 1, h: 'Every setting goes back to how the inverter left the factory: battery type AGM, grid first. With a lithium battery you must set the battery values again. "Saved copy" below puts your own settings back.'}
};
const TIMED = ['output', 'charger', 'maxCharge', 'maxGridCharge', 'second'];

const ANSWER = {
  done: 'Done. The inverter confirms it.', same: 'The inverter already has this value.', sent: 'Accepted. The inverter has no way to show this one back.',
  refused: 'The inverter refused.', ignored: 'The inverter did not take the change. You see what it has now.', unclear: 'No clear answer from the inverter. Check the value on its screen.',
  offline: 'The inverter is not connected. Nothing was sent.', unknown: 'This inverter does not have this setting.', range: 'The inverter does not offer this value. Nothing was sent.',
  pin: 'Wrong PIN. Nothing was changed.', locked: 'Too many wrong PINs. Wait one minute.', setup: 'Choose your Wi-Fi and a PIN first.', badpin: 'A PIN has 4 to 12 digits.',
  ssid: 'Choose your home Wi-Fi.', wifipass: 'A Wi-Fi password has 8 to 63 characters.', address: 'Paste the whole link from Google. It ends in /exec.', badfile: 'This file is not an update for the box.',
  nobox: 'No answer from the box. Is this phone in the same Wi-Fi?', noserver: 'No answer from the server. Check the internet of this phone.', late: 'The box has not picked it up. It is offline, so nothing was changed.',
  login: 'Please sign in again.', password: 'Wrong password.', wait: 'Too many wrong passwords. Try again in 15 minutes.', short: 'Use at least 8 characters.', busy: 'The server is busy. Try again.', trouble: 'Google reports a problem with your server. Try again in a minute.', code: 'This code is not valid any more.'
};

const WARN = {
  inverterFault: 'The inverter reports a fault', busHigh: 'Internal voltage too high', busLow: 'Internal voltage too low', busSoft: 'Internal start failed', short: 'Short circuit on the output',
  outLow: 'Output voltage too low', outHigh: 'Output voltage too high', hot: 'The inverter is too hot', fan: 'A fan is blocked', battHigh: 'Battery voltage too high', battLow: 'Battery is low',
  battEmpty: 'Battery is empty', battDerate: 'Output reduced to protect the battery', overload: 'Overload: too much is switched on', eeprom: 'Memory fault in the inverter', overCurrent: 'Too much current',
  softStart: 'Inverter start failed', selfTest: 'Self test failed', dcOut: 'DC voltage on the output', battOpen: 'Battery is not connected', sensor: 'Current sensor fault', battShort: 'Battery short circuit',
  powerLimit: 'Output power reduced', pvHigh: 'Solar voltage too high', mpptOverload: 'Solar charger overloaded', battTooLow: 'Battery too low to charge', dcdc: 'Battery converter overloaded',
  equalizing: 'The battery is being equalized', gridWave: 'Bad waveform from the grid', gridHz: 'Grid frequency is out of range', parallel: 'The inverters do not agree with each other'
};
const FAULT = {
  1: 'Fan is blocked', 2: 'Too hot', 3: 'Battery voltage too high', 4: 'Battery voltage too low', 5: 'Short circuit on the output, or too hot', 6: 'Output voltage too high', 7: 'Overload for too long',
  8: 'Internal voltage too high', 9: 'Internal start failed', 10: 'Too much solar current', 11: 'Solar voltage too high, or main relay failed', 12: 'Battery converter overloaded', 13: 'Too much discharge current',
  51: 'Too much current', 52: 'Internal voltage too low', 53: 'Inverter start failed', 54: 'Self test failed', 55: 'DC voltage on the output', 56: 'Battery is not connected', 57: 'Current sensor failed',
  58: 'Output voltage too low', 60: 'Power is flowing back into the output', 71: 'Inverters have different firmware', 72: 'Inverters do not share the current', 80: 'Parallel cable fault', 81: 'Main inverter lost',
  82: 'Inverters lost their common beat', 83: 'Inverters see different battery voltages', 84: 'Inverters see different grid voltages', 85: 'Uneven output current', 86: 'Inverters are set to different output modes',
  101: 'Inverter too hot', 102: 'Battery converter too hot', 103: 'Battery voltage too high', 104: 'Solar charger too hot', 105: 'Short circuit on the output', 106: 'Inverter voltage too high', 107: 'Overload',
  108: 'Internal voltage too high', 109: 'Internal start failed', 110: 'Too much solar current', 111: 'Solar voltage too high', 112: 'Too much battery current', 113: 'Too much inverter current', 114: 'Internal voltage too low',
  116: 'DC part in the output', 118: 'Output current sensor', 119: 'Inverter current sensor', 120: 'Battery current sensor', 121: 'Solar current sensor', 122: 'Inverter voltage too low', 123: 'Power flowing back',
  124: 'Main inverter lost', 125: 'Parallel signal fault', 126: 'Battery type does not fit', 127: 'Inverters have different firmware'
};
const MODE = {P: 'starting', S: 'in standby', L: 'on the grid line', Y: 'on the grid, passing it through', B: 'without the grid', C: 'charging', E: 'saving power', F: 'stopped by a fault', D: 'switched off'};
