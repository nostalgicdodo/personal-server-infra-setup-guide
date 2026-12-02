# Template "node": Node.js and npm from Ubuntu's archive.
export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y --no-install-recommends nodejs npm
apt-get clean
rm -rf /var/lib/apt/lists/*
