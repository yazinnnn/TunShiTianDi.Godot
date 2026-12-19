#!/bin/sh
# by westonwrap.sh 调用，在 control.txt/get_controls 重置环境变量之后再覆盖。
# Godot 4.5+ 用 SDL3：muOS 的 gamecontrollerdb 按 SDL2 排序写（按键整体偏移 2），
# 这里按 SDL3 对 muOS-Keys 的实际按钮序号（BTN 在 b0..b12，音量键在 b13/b14）设置。
export SDL_GAMECONTROLLERCONFIG="060000006d750000060700006f730000,muOS-Keys,a:b0,b:b1,x:b2,y:b3,leftshoulder:b4,rightshoulder:b5,lefttrigger:b6,righttrigger:b7,back:b8,start:b9,guide:b10,leftstick:b11,rightstick:b12,dpup:h0.1,dpleft:h0.8,dpright:h0.2,dpdown:h0.4,leftx:a0,lefty:a1,rightx:a2,righty:a3,platform:Linux,"
unset SDL_GAMECONTROLLERCONFIG_FILE
exec "$@"
