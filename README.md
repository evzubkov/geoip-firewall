# GeoIP Firewall

Автоматическая блокировка доступа к серверу по географическому положению с использованием iptables и ipset.

Разрешает входящий трафик только из указанных стран, дополнительно поддерживает whitelist для произвольных IP-адресов и GitHub Actions/Webhooks. Обновление IP-баз происходит автоматически по расписанию, правила восстанавливаются после перезагрузки без ручного вмешательства. При обновлении Let's Encrypt сертификатов порт 80 открывается и закрывается автоматически.

## Установка

Клонируйте репозиторий и отредактируйте конфигурацию **до** запуска установки:

```bash
git clone https://github.com/USERNAME/geoip-firewall.git
cd geoip-firewall

# Настроить страны и параметры
nano config/settings.conf

# Добавить свои IP в whitelist (при необходимости)
nano config/custom-whitelist.txt

# Установить
sudo ./install.sh
```

Настройка происходит только перед установкой. Для изменения параметров после установки выполните `sudo ./uninstall.sh`, отредактируйте конфиг и запустите `sudo ./install.sh` заново.

**Важно:** Перед установкой убедитесь, что ваш текущий IP попадает в список разрешенных стран или добавлен в custom-whitelist.txt, иначе вы потеряете доступ к серверу по SSH.

```bash
# Узнать свой IP
echo $SSH_CLIENT | awk '{print $1}'

# Проверить после установки
sudo ipset test country_ru $YOUR_IP
```

## Конфигурация

### settings.conf

Основной файл настроек -- `config/settings.conf`:

```bash
# Страны для разрешения доступа (ISO 3166-1 alpha-2 коды через пробел)
ALLOWED_COUNTRIES="RU"

# Использовать GitHub whitelist (true/false)
ENABLE_GITHUB_WHITELIST=true

# Интервал автообновления IP-баз (systemd OnCalendar)
UPDATE_INTERVAL="weekly"
# Примеры:
#   daily                - каждый день в полночь
#   weekly               - каждое воскресенье в полночь
#   monthly              - 1-е число месяца в полночь
#   *-*-* 03:00:00       - каждый день в 3:00
#   Sun *-*-* 02:00:00   - каждое воскресенье в 2:00

# Интеграция с Let's Encrypt / certbot (true/false)
CERTBOT_FIREWALL_TOGGLE=true

# Параметры ipset (для тонкой настройки производительности)
IPSET_HASHSIZE=16384
IPSET_MAXELEM=1000000
```

Полный список кодов стран: https://www.ipdeny.com/ipblocks/

### custom-whitelist.txt

Файл `config/custom-whitelist.txt` содержит IP-адреса и подсети, которые всегда будут разрешены независимо от страны. Формат -- один IP или CIDR на строку, строки с `#` игнорируются:

```
# Мой офис
203.0.113.10/32

# VPN сеть
198.51.100.0/24
```

## Интеграция с Let's Encrypt

Поскольку firewall блокирует входящие соединения по географии, HTTP-01 challenge от Let's Encrypt (ACME-серверы находятся за пределами разрешенных стран) будет заблокирован, и обновление сертификатов не пройдет.

Если параметр `CERTBOT_FIREWALL_TOGGLE=true`, установщик создает systemd override для certbot.service. При каждом запуске certbot порт 80 автоматически открывается перед обновлением сертификата и закрывается сразу после -- через скрипты `certbot-open-port.sh` и `certbot-close-port.sh`. Ручного вмешательства не требуется.

## Использование

После установки доступны команды:

```bash
geoip-status    # Проверить статус firewall и информацию об ipset
geoip-update    # Вручную обновить IP-базы
geoip-apply     # Переприменить правила iptables
geoip-enable    # Включить firewall (добавить GEOBLOCK в INPUT)
geoip-disable   # Временно отключить firewall (убрать GEOBLOCK из INPUT)
```

Логи доступны через journalctl:

```bash
sudo journalctl -u geoip-update.service   # Обновление IP-баз
sudo journalctl -u geoip-restore.service      # Восстановление при загрузке
sudo journalctl -u certbot.service          # Обновление сертификатов
sudo journalctl | grep -i geoip              # Все события GeoIP
```

## Порядок правил в цепочке GEOBLOCK

```
1. localhost         -> ACCEPT
2. ESTABLISHED       -> ACCEPT
3. custom whitelist  -> ACCEPT
4. GitHub whitelist  -> ACCEPT (если включен)
5. allowed countries -> ACCEPT
6. all other         -> DROP
```

## Деинсталляция

```bash
sudo ./uninstall.sh
```

Скрипт создаст резервную копию конфигурации, остановит сервисы, удалит правила iptables и ipset, очистит systemd-юниты и симлинки.
