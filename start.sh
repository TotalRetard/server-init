#!/usr/bin/env bash
set -euo pipefail

# Запрос порта SSH напрямую из терминала (/dev/tty работает даже при запуске через curl | bash)
while true; do
    read -rp "Введите новый порт для SSH (1024-65535) [по умолчанию 2222]: " SSH_PORT </dev/tty
    SSH_PORT=${SSH_PORT:-2222}
    if [[ "$SSH_PORT" =~ ^[0-9]+$ ]] && [ "$SSH_PORT" -ge 1024 ] && [ "$SSH_PORT" -le 65535 ]; then
        break
    fi
    echo "Ошибка: введите целое число от 1024 до 65535."
done

echo "Выбран порт SSH: $SSH_PORT"

# 0. Обновление пакетов без интерактивных запросов
export DEBIAN_FRONTEND=noninteractive
export NEEDRESTART_MODE=a
apt-get update -qq
apt-get upgrade -y -o Dpkg::Options::="--force-confdef" -o Dpkg::Options::="--force-confold"

# 1. Блокировка пароля root
passwd -l root

# 2. Пользователь ddos (вход только по ключу, полный sudo без пароля)
id -u ddos &>/dev/null || useradd -m -s /bin/bash ddos
usermod -aG sudo ddos
echo "ddos ALL=(ALL) NOPASSWD:ALL" > /etc/sudoers.d/ddos
chmod 440 /etc/sudoers.d/ddos

# 3. Пользователь amnezia (вход только по ключу, права для развертывания и работы Docker/AWG)
id -u amnezia &>/dev/null || useradd -m -s /bin/bash amnezia
usermod -aG sudo amnezia
usermod -aG docker amnezia 2>/dev/null || true

cat << 'EOF' > /etc/sudoers.d/amnezia
Cmnd_Alias AMNEZIA_CMDS = \
    /usr/bin/docker, \
    /usr/bin/apt-get, \
    /usr/bin/dpkg, \
    /usr/bin/curl, \
    /usr/bin/wget, \
    /usr/bin/gpg, \
    /usr/bin/install, \
    /usr/bin/systemctl, \
    /usr/sbin/ufw, \
    /usr/sbin/iptables, \
    /usr/sbin/ip6tables, \
    /usr/sbin/ip, \
    /usr/sbin/sysctl, \
    /usr/bin/mkdir, \
    /usr/bin/tee, \
    /usr/bin/cat, \
    /usr/bin/rm, \
    /usr/bin/cp, \
    /usr/bin/mv, \
    /usr/bin/chmod, \
    /usr/bin/chown, \
    /usr/bin/sed

amnezia ALL=(ALL) NOPASSWD: AMNEZIA_CMDS
EOF
chmod 440 /etc/sudoers.d/amnezia

# 4. Установка индивидуальных SSH-ключей
mkdir -p /home/ddos/.ssh
echo "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABAQCsXdaBWg5wnF0daV4i+Y9AcqEtV3GgE2/R+0w+w9N8la9Uar3wf0cem42l5afp86oDdp6ChPA2Jh+iTiin/NVkAPs+iOWV0ICCNZ5nyhN3hetLFOkH6mx/B4GAb6BWbhz+fo4SxntFcLhd6UmQ3PWpQRPEkDAQ/ffvTq1DVTE8jxIZ8mQ8Z/op6ZrnEGXThRyXY+IfFoROp5WKeYJJFcx7odfUV2w2FXJOSGixN2iTQ/r+Xgi6hFARPidd779XiOpwdhFUZ0Q2FEqVt1wcGbr8l5AwN8cmjh2mrTRcXUsYV1y/0X7Jx2qb39TDdpdfuJCjVvxqm+R4KO6BAS0TPIvX" > /home/ddos/.ssh/authorized_keys
chown -R ddos:ddos /home/ddos/.ssh
chmod 700 /home/ddos/.ssh
chmod 600 /home/ddos/.ssh/authorized_keys

mkdir -p /home/amnezia/.ssh
echo "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIHJlwgOJiOQlqwrmjGkM0MsqRqTlz3ZwlpiPS4VQ2VBP" > /home/amnezia/.ssh/authorized_keys
chown -R amnezia:amnezia /home/amnezia/.ssh
chmod 700 /home/amnezia/.ssh
chmod 600 /home/amnezia/.ssh/authorized_keys

# 5. Настройка SSH-сервера и открытие порта в UFW (если фаервол включен)
rm -f /etc/ssh/sshd_config.d/*.conf
cat << EOF > /etc/ssh/sshd_config.d/99-hardening.conf
Port ${SSH_PORT}
PermitRootLogin no
PasswordAuthentication no
PubkeyAuthentication yes
ChallengeResponseAuthentication no
UsePAM yes
EOF

if command -v ufw &>/dev/null && ufw status | grep -q "Status: active"; then
    ufw allow "${SSH_PORT}/tcp"
fi

sshd -t

# 6. Установка и настройка Fail2ban
apt-get install -y fail2ban
cat << EOF > /etc/fail2ban/jail.local
[sshd]
enabled = true
port = ${SSH_PORT}
filter = sshd
backend = systemd
maxretry = 3
bantime = 3600
findtime = 600
EOF
systemctl enable --now fail2ban

echo "=========================================="
echo "Готово! Настроен порт SSH: ${SSH_PORT}"
echo "Для перезагрузки и применения всех изменений введите:"
echo "reboot"
echo "=========================================="
