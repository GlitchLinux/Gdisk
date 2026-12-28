#!/bin/bash

sudo rm -f /tmp/.mini-ventoy Gdisk-3.2-Ventoy.img

cat > /tmp/.mini-ventoy << 'EOF'
#!/bin/bash
cd /tmp && sudo rm -rf ventoy-1.1.19/ ventoy-1.1.19-linux.tar.gz
sudo wget -q https://github.com/GlitchLinux/gLiTcH-ISO-Creator/raw/refs/heads/main/Github/ventoy-1.1.19-linux.tar.gz
sudo tar -xvf ventoy-1.1.19-linux.tar.gz
sudo bash /tmp/ventoy-1.1.19/Gdisk-mini-ventoy.sh
EOF

sudo chmod +x /tmp/.mini-ventoy
sudo bash /tmp/.mini-ventoy
sudo cp -f /tmp/Gdisk-3.2-Ventoy.img .
