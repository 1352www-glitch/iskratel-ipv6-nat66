# IPv6_FIX.ps1 v2 - поднимает IPv6-интернет на ПК через роутер Iskratel (NAT66)
# Запускать: IPv6_FIX.bat (сам запросит права администратора)

$ErrorActionPreference = 'Continue'
$ULA  = 'fd2a:b440:85:cb08::/64'
$GW   = 'fe80::1'
$RT   = 'fd2a:b440:85:cb08::1'
$TEST = '2606:4700:4700::1111'
$JUNK = @('2001:db8:aa:')

function Say($t, $c='Gray') { Write-Host $t -ForegroundColor $c }

Say "=== IPv6 FIX ===" Cyan
Say ""

# 1. интерфейс
$iface = Get-NetIPAddress -AddressFamily IPv6 -EA SilentlyContinue |
         Where-Object { $_.IPAddress -like 'fd2a:b440:85:cb08*' } | Select-Object -First 1
if (-not $iface) {
    $nb = Get-NetNeighbor -AddressFamily IPv6 -IPAddress 'fe80::1' -EA SilentlyContinue |
          Where-Object { $_.State -ne 'Unreachable' } | Select-Object -First 1
    if ($nb) { $iface = Get-NetIPAddress -AddressFamily IPv6 -InterfaceIndex $nb.ifIndex -EA SilentlyContinue | Select-Object -First 1 }
}
if (-not $iface) {
    Say "[!] Не нашёл интерфейс с IPv6. Проверь кабель." Red
    Read-Host "Enter"; exit 1
}
$idx = $iface.ifIndex
$alias = $iface.InterfaceAlias
Say "[1] Интерфейс: $alias (index $idx)" Green

# 2. удалить мусорные адреса от тестовых RA
Say "[2] Чищу мусорные адреса..." Yellow
$removed = 0
foreach ($j in $JUNK) {
    $bad = Get-NetIPAddress -AddressFamily IPv6 -EA SilentlyContinue |
           Where-Object { $_.InterfaceIndex -eq $idx -and $_.IPAddress.StartsWith($j) }
    foreach ($b in $bad) {
        $ip = $b.IPAddress
        # 1) пробуем удалить
        $null = netsh interface ipv6 delete address "$alias" "$ip" 2>&1
        if (-not (Get-NetIPAddress -IPAddress $ip -EA SilentlyContinue)) {
            Say "    удалён $ip"; $removed++; continue
        }
        # 2) не удалился (RA-адрес) — запрещаем использовать как источник
        try {
            Set-NetIPAddress -IPAddress $ip -SkipAsSource $true -EA Stop
            Say "    $ip -> SkipAsSource (не источник)"; $removed++
        } catch {
            Say "    $ip не удалось ни удалить, ни пометить" Red
        }
    }
}
Say "    обработано: $removed" Gray

# 3. маршруты
Say "[3] Маршруты..." Yellow
$null = netsh interface ipv6 delete route $ULA "$alias" 2>&1
$null = netsh interface ipv6 delete route ::/0  "$alias" 2>&1
$a = netsh interface ipv6 add route $ULA "$alias" ::
$b = netsh interface ipv6 add route ::/0  "$alias" $GW
Say "    on-link $ULA  -> $a"
Say "    default via $GW -> $b"

# 3b. приоритет нашего префикса (чтобы Windows брал fd2a как источник)
Say "[3b] Приоритет префикса fd2a..." Yellow
$null = netsh interface ipv6 delete prefixpolicy "fd2a:b440:85:cb08::/64" 2>&1
$pp = netsh interface ipv6 add prefixpolicy prefix="fd2a:b440:85:cb08::/64" precedence=60 label=1 2>&1
Say "    $pp" Gray

# 4. проверка
Say ""
Say "=== ПРОВЕРКА ===" Cyan
Start-Sleep -Seconds 2

# какой адрес реально выберет Windows
$src = (Find-NetRoute -RemoteIPAddress $TEST -EA SilentlyContinue | Select-Object -First 1).SourceIPAddress
Say "  source для интернета: $src" $(if ($src -like 'fd2a*') { 'Green' } else { 'Yellow' })

$routerOk = (ping -6 -n 2 $RT 2>$null | Out-String) -match '\(0%'
Say ("  роутер  {0} ... {1}" -f $RT, $(if($routerOk){'OK'}else{'НЕТ'})) $(if($routerOk){'Green'}else{'Red'})

$netOk = (ping -6 -n 3 $TEST 2>$null | Out-String) -match '\(0%'
Say ("  интернет {0} ... {1}" -f $TEST, $(if($netOk){'OK'}else{'НЕТ'})) $(if($netOk){'Green'}else{'Red'})

Say ""
if ($netOk) {
    Say "IPv6 РАБОТАЕТ." Green
} elseif ($routerOk -and $src -notlike 'fd2a*') {
    Say "Мусорный адрес ещё держится ($src)." Yellow
    Say "Перезагрузка ПК уберёт его окончательно." Yellow
} elseif ($routerOk) {
    Say "Роутер виден, интернет нет. Скинь вывод." Yellow
} else {
    Say "Роутер не виден по IPv6. Скинь вывод." Red
}
Say ""
Read-Host "Enter чтобы закрыть"
