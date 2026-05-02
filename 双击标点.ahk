#Requires AutoHotkey v2.0
#SingleInstance Force
#UseHook

; 双击标点：中文输入法标点增强工具，适用于 AutoHotkey v2。
;
; 核心行为：
;   - 第一次按标点键：原样放行，让输入法正常输出中文/全角符号。
;   - 短时间内第二次按同一个标点键：退格删除第一次输入，再输出英文/半角符号。
;   - 不读取输入框内容，不使用剪贴板，不判断输入法状态。
;
; 配置存储：
;   - 配置写入当前用户注册表：HKCU\Software\DoubleTapPunctuation
;   - 发布时仍然只需要一个 exe 文件。

global AppName := "双击标点"
global DeveloperName := "练家跃"
global DeveloperEmail := "lianjiayue@j72y.onmicrosoft.com"
global RegKey := "HKEY_CURRENT_USER\Software\DoubleTapPunctuation"
global ConfigVersion := "5"
global DoubleTapMs := 200
global EnableShiftCombos := true
global MappingsText := ""
global LastKeyName := ""
global LastKeyTime := 0
global LastPressId := 0
global ConfigGui := unset
global HelpGui := unset

LoadSettings()
SetupTrayMenu()
RegisterConfiguredHotkeys()
ShowFirstRunGuideIfNeeded()

LoadSettings() {
    global RegKey, ConfigVersion, DoubleTapMs, EnableShiftCombos, MappingsText

    DoubleTapMs := ClampInteger(ReadReg("DoubleTapMs", "200"), 50, 1000, 200)
    EnableShiftCombos := ReadReg("EnableShiftCombos", "1") = "1"
    if (ReadReg("ConfigVersion", "0") != ConfigVersion) {
        MappingsText := DefaultMappings()
        SaveSettings(DoubleTapMs, EnableShiftCombos, MappingsText)
    } else {
        MappingsText := ReadReg("Mappings", DefaultMappings())
    }
}

SaveSettings(doubleTapMsValue, enableShiftCombosValue, mappingsValue) {
    global RegKey, ConfigVersion
    RegWrite String(doubleTapMsValue), "REG_SZ", RegKey, "DoubleTapMs"
    RegWrite enableShiftCombosValue ? "1" : "0", "REG_SZ", RegKey, "EnableShiftCombos"
    RegWrite mappingsValue, "REG_SZ", RegKey, "Mappings"
    RegWrite ConfigVersion, "REG_SZ", RegKey, "ConfigVersion"
}

ReadReg(valueName, defaultValue) {
    global RegKey
    try {
        return RegRead(RegKey, valueName, defaultValue)
    } catch {
        return defaultValue
    }
}

SetupTrayMenu() {
    A_TrayMenu.Delete()
    A_TrayMenu.Add("暂停功能", ToggleSuspend)
    A_TrayMenu.Add("打开配置", ShowConfig)
    A_TrayMenu.Add("查看帮助", ShowHelp)
    A_TrayMenu.Add()
    A_TrayMenu.Add("重载脚本", ReloadApp)
    A_TrayMenu.Add("隐藏图标", HideTrayIcon)
    A_TrayMenu.Add("退出", ExitAppHandler)
    A_IconTip := AppName
}

RegisterConfiguredHotkeys() {
    global MappingsText, EnableShiftCombos

    mappings := ParseMappings(MappingsText)
    for mapping in mappings {
        if (!mapping.enabled)
            continue
        if (mapping.isShift && !EnableShiftCombos)
            continue

        try {
            Hotkey(mapping.hotkey, HandlePunctuationKey.Bind(mapping.hotkey, mapping.sendKey, mapping.output, mapping.backspaces), "On")
        } catch as err {
            MsgBox "注册热键失败：`n" mapping.hotkey "`n`n" err.Message, AppName, "Icon!"
        }
    }
}

HandlePunctuationKey(keyName, sendKey, englishSymbol, backspaceCount, *) {
    global DoubleTapMs, LastKeyName, LastKeyTime, LastPressId

    now := A_TickCount
    if (LastKeyName = keyName && now - LastKeyTime <= DoubleTapMs) {
        ReplaceByBackspace(englishSymbol, backspaceCount)
        ResetLastKey()
        return
    }

    SendOriginalKey(sendKey)
    LastKeyName := keyName
    LastKeyTime := now
    LastPressId += 1
    thisPressId := LastPressId
    SetTimer(ResetLastKeyIfCurrent.Bind(thisPressId), -DoubleTapMs)
}

ReplaceByBackspace(englishSymbol, backspaceCount := 1) {
    Send "{Backspace " backspaceCount "}"
    SendText englishSymbol
}

SendOriginalKey(sendKey) {
    if SubStr(sendKey, 1, 1) = "+" {
        baseKey := SubStr(sendKey, 2)
        Send "{Blind}" FormatKeyForSend(baseKey)
    } else {
        Send "{Blind}" FormatKeyForSend(sendKey)
    }
}

FormatKeyForSend(keyName) {
    if RegExMatch(keyName, "^SC[0-9A-Fa-f]+$")
        return "{" keyName "}"
    return keyName
}

ResetLastKey() {
    global LastKeyName, LastKeyTime, LastPressId
    LastKeyName := ""
    LastKeyTime := 0
    LastPressId += 1
}

ResetLastKeyIfCurrent(pressId) {
    global LastPressId
    if (pressId = LastPressId)
        ResetLastKey()
}

ParseMappings(text) {
    mappings := []
    lineNo := 0

    Loop Parse text, "`n", "`r" {
        lineNo += 1
        line := Trim(A_LoopField)
        if (line = "" || SubStr(line, 1, 1) = "#")
            continue

        fields := StrSplit(line, A_Tab)
        if (fields.Length < 7)
            throw Error("第 " lineNo " 行配置字段不足。每行需要 7 列，用 Tab 分隔。")

        try {
            backspaces := ClampInteger(fields[4], 1, 5, 1)
        } catch {
            throw Error("第 " lineNo " 行的退格次数不是有效数字。")
        }

        mappings.Push({
            hotkey: Trim(fields[1]),
            sendKey: Trim(fields[2]),
            output: fields[3],
            backspaces: backspaces,
            enabled: Trim(fields[5]) = "1",
            isShift: Trim(fields[6]) = "1",
            desc: fields[7]
        })
    }

    return mappings
}

DefaultMappings() {
    rows := []
    AddMap(rows, "$,", ",", ",", 1, 1, 0, "中文逗号")
    AddMap(rows, "$.", ".", ".", 1, 1, 0, "中文句号")
    AddMap(rows, "$/", "/", "/", 1, 1, 0, "顿号")
    AddMap(rows, "$;", ";", ";", 1, 1, 0, "中文分号")
    AddMap(rows, "$'", "'", "'", 1, 1, 0, "中文单引号")
    AddMap(rows, "$[", "[", "[", 1, 1, 0, "中文左括号/左书名类括号")
    AddMap(rows, "$]", "]", "]", 1, 1, 0, "中文右括号/右书名类括号")
    AddMap(rows, "$\", "\", "\", 1, 1, 0, "顿号")
    AddMap(rows, "$-", "-", "-", 1, 1, 0, "横线")
    AddMap(rows, "$=", "=", "=", 1, 1, 0, "等号")
    AddMap(rows, "$SC029", "SC029", "``", 1, 1, 0, "间隔号")
    AddMap(rows, "$+,", "+,", "<", 1, 1, 1, "左书名号")
    AddMap(rows, "$+.", "+.", ">", 1, 1, 1, "右书名号")
    AddMap(rows, "$+/", "+/", "?", 1, 1, 1, "中文问号")
    AddMap(rows, "$+;", "+;", ":", 1, 1, 1, "中文冒号")
    AddMap(rows, "$+'", "+'", Chr(34), 1, 1, 1, "中文双引号")
    AddMap(rows, "$+[", "+[", "{", 1, 1, 1, "左花括号")
    AddMap(rows, "$+]", "+]", "}", 1, 1, 1, "右花括号")
    AddMap(rows, "$+\", "+\", "|", 1, 1, 1, "竖线")
    AddMap(rows, "$+-", "+-", "_", 2, 1, 1, "中文破折号；通常是两个字符，对应英文下划线")
    AddMap(rows, "$+=", "+=", "+", 1, 1, 1, "加号")
    AddMap(rows, "$+SC029", "+SC029", "~", 1, 1, 1, "波浪号")
    AddMap(rows, "$+1", "+1", "!", 1, 1, 1, "中文感叹号")
    AddMap(rows, "$+2", "+2", "@", 1, 1, 1, "at 符号")
    AddMap(rows, "$+3", "+3", "#", 1, 1, 1, "井号")
    AddMap(rows, "$+4", "+4", "$", 1, 1, 1, "人民币符号")
    AddMap(rows, "$+5", "+5", "%", 1, 1, 1, "百分号")
    AddMap(rows, "$+6", "+6", "^", 2, 1, 1, "中文省略号通常是两个字符")
    AddMap(rows, "$+7", "+7", "&", 1, 1, 1, "与号")
    AddMap(rows, "$+8", "+8", "*", 1, 1, 1, "星号")
    AddMap(rows, "$+9", "+9", "(", 1, 1, 1, "全角左圆括号")
    AddMap(rows, "$+0", "+0", ")", 1, 1, 1, "全角右圆括号")
    return JoinLines(rows)
}

AddMap(rows, hotkey, sendKey, output, backspaces, enabled, isShift, desc) {
    rows.Push(hotkey A_Tab sendKey A_Tab output A_Tab backspaces A_Tab enabled A_Tab isShift A_Tab desc)
}

JoinLines(rows) {
    text := ""
    for row in rows
        text .= (text = "" ? "" : "`n") row
    return text
}

ShowConfig(*) {
    global AppName, DoubleTapMs, EnableShiftCombos, MappingsText, ConfigGui

    try ConfigGui.Destroy()

    ConfigGui := Gui("+Resize", AppName " - 配置")
    ConfigGui.SetFont("s9", "Microsoft YaHei UI")
    ConfigGui.AddText("xm ym", "双击间隔，单位毫秒：")
    intervalEdit := ConfigGui.AddEdit("x+8 yp-3 w80 Number", String(DoubleTapMs))
    shiftCheck := ConfigGui.AddCheckbox("x+18 yp+4 Checked" (EnableShiftCombos ? "1" : "0"), "启用 Shift 组合键")
    ConfigGui.AddText("xm y+12", "按键配置：勾选启用；双击某一行可以修改输出符号和退格次数。")

    mappingsList := ConfigGui.AddListView("xm y+6 w820 h360 Checked Grid -Multi", ["类型", "按键", "输出", "退格", "说明", "热键", "原键", "Shift标记"])
    mappingsList.ModifyCol(1, 130)
    mappingsList.ModifyCol(2, 230)
    mappingsList.ModifyCol(3, 70)
    mappingsList.ModifyCol(4, 55)
    mappingsList.ModifyCol(5, 360)
    mappingsList.ModifyCol(6, 0)
    mappingsList.ModifyCol(7, 0)
    mappingsList.ModifyCol(8, 0)
    LoadMappingsIntoListView(mappingsList, MappingsText)
    mappingsList.OnEvent("DoubleClick", EditMappingRow.Bind(mappingsList))

    saveButton := ConfigGui.AddButton("xm y+10 w90", "保存")
    defaultButton := ConfigGui.AddButton("x+8 yp w110", "恢复默认")
    helpButton := ConfigGui.AddButton("x+8 yp w90", "帮助")
    cancelButton := ConfigGui.AddButton("x+8 yp w90", "取消")
    saveButton.OnEvent("Click", SafeEvent.Bind(SaveConfigFromGui.Bind(intervalEdit, shiftCheck, mappingsList)))
    defaultButton.OnEvent("Click", SafeEvent.Bind(RestoreDefaultConfig.Bind(intervalEdit, shiftCheck, mappingsList)))
    helpButton.OnEvent("Click", SafeEvent.Bind(ShowHelp))
    cancelButton.OnEvent("Click", (*) => ConfigGui.Hide())

    buttons := [saveButton, defaultButton, helpButton, cancelButton]
    ConfigGui.OnEvent("Size", ConfigGuiResized.Bind(mappingsList, buttons))
    ConfigGui.Show()
}

SaveConfigFromGui(intervalEdit, shiftCheck, mappingsList, *) {
    global AppName

    interval := ClampInteger(intervalEdit.Value, 50, 1000, 200)
    mappings := ListViewToMappingsText(mappingsList)

    try {
        ParseMappings(mappings)
    } catch as err {
        MsgBox err.Message, AppName " - 配置错误", "Icon!"
        return
    }

    SaveSettings(interval, shiftCheck.Value = 1, mappings)
    MsgBox "配置已保存。脚本会立即重载，让新配置生效。", AppName, "Iconi"
    Reload
}

RestoreDefaultConfig(intervalEdit, shiftCheck, mappingsList, *) {
    intervalEdit.Value := "200"
    shiftCheck.Value := 1
    LoadMappingsIntoListView(mappingsList, DefaultMappings())
}

ShowHelp(*) {
    global AppName, HelpGui

    try HelpGui.Destroy()

    HelpGui := Gui("+Resize", AppName " - 帮助")
    HelpGui.SetFont("s9", "Microsoft YaHei UI")
    content := GetHelpText()
    helpEdit := HelpGui.AddEdit("xm ym w820 h520 ReadOnly -Wrap HScroll", content)
    closeButton := HelpGui.AddButton("xm y+10 w90", "关闭")
    closeButton.OnEvent("Click", (*) => HelpGui.Hide())
    HelpGui.OnEvent("Size", HelpGuiResized.Bind(helpEdit, closeButton))
    HelpGui.Show()
}

LoadMappingsIntoListView(listView, mappingsText) {
    listView.Delete()
    mappings := ParseMappings(mappingsText)
    for mapping in mappings {
        listView.Add(
            mapping.enabled ? "Check" : "",
            MappingTypeLabel(mapping),
            FriendlyKeyName(mapping.sendKey),
            mapping.output,
            mapping.backspaces,
            mapping.desc,
            mapping.hotkey,
            mapping.sendKey,
            mapping.isShift ? "1" : "0"
        )
    }
}

ListViewToMappingsText(listView) {
    rows := []
    Loop listView.GetCount() {
        row := A_Index
        hotkey := listView.GetText(row, 6)
        sendKey := listView.GetText(row, 7)
        output := listView.GetText(row, 3)
        backspaces := listView.GetText(row, 4)
        enabled := listView.GetNext(row - 1, "Checked") = row ? "1" : "0"
        isShift := listView.GetText(row, 8)
        desc := listView.GetText(row, 5)
        rows.Push(hotkey A_Tab sendKey A_Tab output A_Tab backspaces A_Tab enabled A_Tab isShift A_Tab desc)
    }
    return JoinLines(rows)
}

MappingTypeLabel(mapping) {
    return mapping.isShift ? "Shift 组合" : "普通按键"
}

EditMappingRow(listView, ctrlObj, rowNumber) {
    global AppName
    try {
        if (rowNumber = 0)
            return

    keyName := listView.GetText(rowNumber, 2)
    currentOutput := listView.GetText(rowNumber, 3)
    currentBackspaces := listView.GetText(rowNumber, 4)

        outputResult := InputBox("双击 " keyName " 后输出什么英文/半角符号？", AppName " - 修改输出", "w380 h140", currentOutput)
        if (outputResult.Result != "OK")
            return
        if (outputResult.Value = "") {
            MsgBox "输出符号不能为空。", AppName, "Icon!"
            return
        }

        backspaceResult := InputBox("第二次按键前先退格几次？普通符号通常为 1，省略号/破折号通常为 2。", AppName " - 修改退格次数", "w430 h150", currentBackspaces)
        if (backspaceResult.Result != "OK")
            return

        backspaces := ClampInteger(backspaceResult.Value, 1, 5, Integer(currentBackspaces))
        listView.Modify(
        rowNumber,
        ,
        listView.GetText(rowNumber, 1),
        keyName,
        outputResult.Value,
        backspaces,
        listView.GetText(rowNumber, 5),
        listView.GetText(rowNumber, 6),
        listView.GetText(rowNumber, 7),
            listView.GetText(rowNumber, 8)
        )
    } catch as err {
        MsgBox "修改配置时出错：`n" err.Message, AppName, "Icon!"
    }
}

ConfigGuiResized(listView, buttons, guiObj, minMax, width, height) {
    if (minMax = -1)
        return
    newWidth := Max(500, width - 24)
    newHeight := Max(180, height - 105)
    listView.Move(, , newWidth, newHeight)
    listView.ModifyCol(1, 130)
    listView.ModifyCol(2, 230)
    listView.ModifyCol(5, Max(180, newWidth - 520))
    listView.ModifyCol(6, 0)
    listView.ModifyCol(7, 0)
    listView.ModifyCol(8, 0)

    buttonY := Max(205, height - 38)
    buttonX := 12
    widths := [90, 110, 90, 90]
    for index, button in buttons {
        button.Move(buttonX, buttonY, widths[index])
        buttonX += widths[index] + 8
    }
}

HelpGuiResized(helpEdit, closeButton, guiObj, minMax, width, height) {
    if (minMax = -1)
        return
    helpEdit.Move(, , Max(500, width - 24), Max(220, height - 65))
    closeButton.Move(12, Max(240, height - 38), 90)
}

FriendlyKeyName(sendKey) {
    switch sendKey {
        case ",": return "，中文逗号"
        case ".": return "。中文句号"
        case "/": return "、顿号"
        case ";": return "；中文分号"
        case "'": return "’中文单引号"
        case "[": return "【左方头括号"
        case "]": return "】右方头括号"
        case "\": return "、顿号"
        case "-": return "－横线"
        case "=": return "＝等号"
        case "SC029": return "·间隔号"
        case "+,": return "《左书名号"
        case "+.": return "》右书名号"
        case "+/": return "？中文问号"
        case "+;": return "：中文冒号"
        case "+'": return "“中文双引号"
        case "+[": return "｛左花括号"
        case "+]": return "｝右花括号"
        case "+\": return "｜竖线"
        case "+-": return "——中文破折号"
        case "+=": return "＋加号"
        case "+SC029": return "～波浪号"
        case "+1": return "！中文感叹号"
        case "+2": return "＠at 符号"
        case "+3": return "＃井号"
        case "+4": return "￥人民币符号"
        case "+5": return "％百分号"
        case "+6": return "……中文省略号"
        case "+7": return "＆与号"
        case "+8": return "＊星号"
        case "+9": return "（中文左圆括号"
        case "+0": return "）中文右圆括号"
        default: return sendKey
    }
}

ShowFirstRunGuideIfNeeded() {
    global AppName, RegKey
    if (ReadReg("FirstRunShown", "0") = "1")
        return

    MsgBox FirstRunText(), AppName " - 首次启动说明", "Iconi"
    RegWrite "1", "REG_SZ", RegKey, "FirstRunShown"
}

FirstRunText() {
    global DeveloperName, DeveloperEmail
    text := "
(
欢迎使用双击标点。

核心行为：
第一次按标点键时，程序会原样放行，让中文输入法正常输出中文/全角符号。
短时间内第二次按同一个标点键时，程序会退格删除第一次输入的符号，再输出英文/半角符号。

例子：
中文模式下快速按两次 .，通常会得到英文 .
中文模式下快速按两次 ,，通常会得到英文 ,

重要限制：
程序不判断输入法状态，所以英文模式下快速输入 .. 会被折叠成一个 .
程序不兼容输入法或编辑器的成对符号自动补全，请按需关闭相关自动补全功能。
如果要在以管理员权限运行的应用里生效，请也以管理员身份运行本程序。

可以在托盘图标右键菜单里打开配置、暂停功能、查看帮助或退出。

开发者：{DeveloperName}
邮箱：{DeveloperEmail}
)"
    return StrReplace(StrReplace(text, "{DeveloperName}", DeveloperName), "{DeveloperEmail}", DeveloperEmail)
}

GetHelpText() {
    global DeveloperName, DeveloperEmail
    text := "
(
双击标点帮助

开发者：{DeveloperName}
邮箱：{DeveloperEmail}

一、核心行为
第一次按标点键：原样放行。
第二次在双击间隔内按同一个标点键：执行 Backspace，再输入配置里的英文符号。

二、为什么使用 Backspace 方案
这个方案简单、稳定，不读取输入框内容，不使用剪贴板，也不会在终端里发送 Ctrl+C。
代价是程序不知道当前输入法是中文还是英文。

三、已知限制
1. 英文模式下快速输入 .. 会被折叠成一个 .
2. 如果输入法或编辑器开启了成对符号自动补全，例如自动补全 （），本程序不会专门兼容，可能留下另一半符号。
3. 输入密码时建议暂停功能，避免双击误触影响输入结果。
4. Shift+6 的中文省略号“……”和 Shift+- 的中文破折号“——”通常是两个字符，默认退格两次。Shift+- 默认输出英文下划线“_”。
5. 如果目标应用是以管理员权限运行的，本程序也需要以管理员身份运行，否则 Windows 会阻止低权限程序向高权限窗口发送输入。

四、配置说明
配置保存在当前用户注册表中：
HKCU\Software\DoubleTapPunctuation

配置界面里可以调整：
1. 双击间隔：越小越不容易误触，越大越容易触发。
2. 启用 Shift 组合键：关闭后，Shift+数字/Shift+标点这些组合不会被接管。
3. 单个按键启用状态：勾选表示启用，不勾选表示禁用。
4. 输出：双击后输出的英文/半角符号。
5. 退格：第二次按键时先退格几次。普通符号通常是 1，中文省略号“……”和破折号“——”通常是 2。

配置表里的“类型”：
普通按键：不按 Shift 的符号键。
Shift 组合：按住 Shift 后输入的符号键，受“启用 Shift 组合键”总开关控制。

修改单个按键：
在配置表里双击某一行，可以修改它的输出符号和退格次数。

五、常用例子
. 句号键：中文模式下第一次输出“。”，第二次快速按下后变成“.”。
, 逗号键：中文模式下第一次输出“，”或“、”，第二次快速按下后变成“,”。
Shift + 6：中文模式下常输出“……”，第二次快速按下后退格两次并输出“^”。

六、托盘菜单
暂停功能：真正禁用/恢复标点热键。
打开配置：调整双击间隔、启用 Shift 组合、编辑按键表。
查看帮助：打开此帮助。
重载脚本：重新读取配置并启动。
隐藏图标：隐藏托盘图标，隐藏后可在任务管理器结束进程。
退出：关闭程序。
)"
    return StrReplace(StrReplace(text, "{DeveloperName}", DeveloperName), "{DeveloperEmail}", DeveloperEmail)
}

ToggleSuspend(*) {
    global AppName
    try {
        Suspend -1
        if A_IsSuspended
            A_TrayMenu.Check("暂停功能")
        else
            A_TrayMenu.Uncheck("暂停功能")
    } catch as err {
        MsgBox "切换暂停状态时出错：`n" err.Message, AppName, "Icon!"
    }
}

SafeEvent(callback, params*) {
    global AppName
    try {
        callback.Call(params*)
    } catch as err {
        MsgBox "操作失败：`n" err.Message, AppName, "Icon!"
    }
}

ReloadApp(*) {
    Reload
}

HideTrayIcon(*) {
    A_IconHidden := true
}

ExitAppHandler(*) {
    ExitApp
}

ClampInteger(value, minValue, maxValue, fallback) {
    try {
        number := Integer(value)
    } catch {
        return fallback
    }
    if (number < minValue)
        return minValue
    if (number > maxValue)
        return maxValue
    return number
}
