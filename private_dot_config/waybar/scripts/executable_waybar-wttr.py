#!/usr/bin/env python

import html
import json
import re
import requests
from datetime import datetime

# Nerd Font md-weather icons (same font as the rest of the bar)
WEATHER_CODES = {
    '113': '󰖙',  # Sunny
    '116': '󰖕',  # PartlyCloudy
    '119': '󰖐',  # Cloudy
    '122': '󰖐',  # VeryCloudy
    '143': '󰖑',  # Fog
    '176': '󰖗',  # LightShowers
    '179': '󰙿',  # LightSleetShowers
    '182': '󰙿',  # LightSleet
    '185': '󰙿',  # LightSleet
    '200': '󰙾',  # ThunderyShowers
    '227': '󰖘',  # LightSnow
    '230': '󰼶',  # HeavySnow
    '248': '󰖑',  # Fog
    '260': '󰖑',  # Fog
    '263': '󰖗',  # LightShowers
    '266': '󰖗',  # LightRain
    '281': '󰙿',  # LightSleet
    '284': '󰙿',  # LightSleet
    '293': '󰖗',  # LightRain
    '296': '󰖗',  # LightRain
    '299': '󰖖',  # HeavyShowers
    '302': '󰖖',  # HeavyRain
    '305': '󰖖',  # HeavyShowers
    '308': '󰖖',  # HeavyRain
    '311': '󰙿',  # LightSleet
    '314': '󰙿',  # LightSleet
    '317': '󰙿',  # LightSleet
    '320': '󰖘',  # LightSnow
    '323': '󰖘',  # LightSnowShowers
    '326': '󰖘',  # LightSnowShowers
    '329': '󰼶',  # HeavySnow
    '332': '󰼶',  # HeavySnow
    '335': '󰼶',  # HeavySnowShowers
    '338': '󰼶',  # HeavySnow
    '350': '󰙿',  # LightSleet
    '353': '󰖗',  # LightShowers
    '356': '󰖖',  # HeavyShowers
    '359': '󰖖',  # HeavyRain
    '362': '󰙿',  # LightSleetShowers
    '365': '󰙿',  # LightSleetShowers
    '368': '󰖘',  # LightSnowShowers
    '371': '󰼶',  # HeavySnowShowers
    '374': '󰙿',  # LightSleetShowers
    '377': '󰙿',  # LightSleet
    '386': '󰙾',  # ThunderyShowers
    '389': '󰙾',  # ThunderyHeavyRain
    '392': '󰙾',  # ThunderySnowShowers
    '395': '󰼶',  # HeavySnowShowers
}
day_names = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]

data = {}


weather = requests.get("https://wttr.in/?format=j1").json()


def format_time(time):
    return time.replace("00", "").zfill(2)


# tooltip highlighting (Pango markup), colors from the bar palette
COLD, WARM, HOT = "#89b4fa", "#f9e2af", "#fab387"
KEYWORDS = [
    (r"rain\w*|drizzle|showers?|torrential", "#89b4fa"),
    (r"snow\w*|sleet|frost|ice pellets|blizzard|freezing", "#89dceb"),
    (r"mist|fog|overcast|cloud\w*|haze", "#a6adc8"),
    (r"thunder\w*", "#f38ba8"),
    (r"sun\w*|clear", "#f9e2af"),
    (r"wind\w*", "#94e2d5"),
]
KEYWORDS_RE = re.compile(
    "|".join(f"(?P<k{i}>\\b(?:{pat})\\b)" for i, (pat, _) in enumerate(KEYWORDS)), re.IGNORECASE
)
WEEKDAY = "#cba6f7"
LOW_CHANCE = 30  # percent; lower chances are faded


def temp(value):
    t = int(value)
    color = COLD if t <= 0 else HOT if t > 25 else WARM if t > 15 else None
    text = f"{value}°"
    return f"<span color='{color}'>{text}</span>" if color else text


def highlight(text):
    def repl(m):
        color = KEYWORDS[int(m.lastgroup[1:])][1]
        return f"<span color='{color}'>{m.group(0)}</span>"
    return KEYWORDS_RE.sub(repl, html.escape(text))


# hourly grid: one tab-separated column per 3h slot (Pango tab stops every 8 chars keep columns aligned;
# a cell must stay under ~7 chars or it spills into the next column)
CONDITIONS = {}  # weatherCode -> (short word, color)
for codes, word, color in [
    ("113", "Sunny", "#f9e2af"),
    ("116", "Part", "#cdd6f4"),
    ("119 122", "Cloud", "#a6adc8"),
    ("143 248 260", "Fog", "#a6adc8"),
    ("176 263 266 293 296 353", "Rain", "#89b4fa"),
    ("299 302 305 308 356 359", "Pour", "#89b4fa"),
    ("179 182 185 281 284 311 314 317 320 350 362 365 374 377", "Sleet", "#89dceb"),
    ("227 230 323 326 329 332 335 338 368 371", "Snow", "#89dceb"),
    ("200 386 389 392 395", "Storm", "#f38ba8"),
]:
    for code in codes.split():
        CONDITIONS[code] = (word, color)
# precipitation shown in the grid: (wttr key, icon, color); the most likely one wins
PRECIP = [
    ("chanceofthunder", "\U000f0241", "#f38ba8"),
    ("chanceofsnow", "\U000f0717", "#89dceb"),
    ("chanceofrain", "\U000f058c", "#89b4fa"),
]
HOUR_COLOR = "#6c7086"


def hour_cells(hour):
    word, color = CONDITIONS.get(hour['weatherCode'], ("?", None))
    icon = WEATHER_CODES.get(hour['weatherCode'], "")
    # no space after the icon: a 5-letter word plus a space would overflow the 8-char tab column
    cond = f"<span color='{color}'>{icon}{word}</span>" if color else f"{icon}{word}"
    key, picon, pcolor = max(PRECIP, key=lambda p: int(hour[p[0]]))
    chance = int(hour[key])
    precip = ""
    if chance > 0:
        fade = " alpha='50%'" if chance < LOW_CHANCE else ""
        precip = f"<span color='{pcolor}'{fade}>{picon} {chance}%</span>"
    return f"<span color='{HOUR_COLOR}'>{format_time(hour['time'])}</span>", cond, temp(hour['FeelsLikeC']), precip


def hourly_grid(day, today):
    rows = [[], [], [], []]
    for hour in day['hourly']:
        past = today and int(format_time(hour['time'])) < datetime.now().hour - 2
        for row, cell in zip(rows, ("",) * 4 if past else hour_cells(hour)):
            row.append(cell)
    lines = ["\t".join(row).rstrip("\t") for row in rows]
    return "".join(line + "\n" for line in lines if line)


tempint = int(weather['current_condition'][0]['FeelsLikeC'])
extrachar = ''
if tempint > 0 and tempint < 10:
    extrachar = '+'

data['text'] = ''+WEATHER_CODES[weather['current_condition'][0]['weatherCode']] + \
    " "+extrachar+weather['current_condition'][0]['FeelsLikeC']+"°"

data['tooltip'] = ""
# data['tooltip'] += f"<b>{weather['current_condition'][0]['localObsDateTime']}</b>\n"
data['tooltip'] += f"<b>{highlight(weather['current_condition'][0]['weatherDesc'][0]['value'])} {temp(weather['current_condition'][0]['temp_C'])}</b>\n"
data['tooltip'] += f"Feels like: {temp(weather['current_condition'][0]['FeelsLikeC'])}\n"
data['tooltip'] += f"Wind: {weather['current_condition'][0]['windspeedKmph']}Km/h\n"
data['tooltip'] += f"Humidity: {weather['current_condition'][0]['humidity']}%\n"
for i, day in enumerate(weather['weather']):
    data['tooltip'] += f"\n<b>"
    if i == 0:
        data['tooltip'] += "Today, "
    if i == 1:
        data['tooltip'] += "Tomorrow, "
    data['tooltip'] += f"{day['date']} (<span color='{WEEKDAY}'>{day_names[datetime.strptime(day['date'], "%Y-%m-%d").weekday()]}</span>)</b>\n"
    data['tooltip'] += f"󱃂 {temp(day['maxtempC'])} 󱃃 {temp(day['mintempC'])} "
    data['tooltip'] += f"󰖜 {day['astronomy'][0]['sunrise']} 󰖛 {day['astronomy'][0]['sunset']}\n"
    data['tooltip'] += hourly_grid(day, i == 0)


print(json.dumps(data))
