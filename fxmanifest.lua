fx_version 'cerulean'
game 'gta5'
lua54 'yes'

name 'vvil_keiba'
description 'Horse race betting with eight ticket types, a betting clerk, a phone app, a TV and big screens'
author 'Virtual Village'
version '1.0.0'
repository 'https://github.com/YabusameR/vvil_keiba'

shared_scripts { '@ox_lib/init.lua', 'config.lua', 'locales.lua', 'shared.lua' }
client_script 'client.lua'
server_scripts { '@oxmysql/lib/MySQL.lua', 'bridge.lua', 'server.lua' }

ui_page 'html/index.html'
files { 'html/index.html', 'html/locales.js', 'html/app.js', 'html/style.css', 'html/board.html', 'html/big.html', 'html/icon.svg' }

dependencies { 'ox_lib', 'oxmysql', 'ox_target' }
