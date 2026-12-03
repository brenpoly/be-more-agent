#!/bin/bash

# Define colors for output
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m' # No Color

# Always run from the repo folder, wherever the script is called from
cd "$(dirname "$0")"

WHISPER_TAG="v1.9.6"
VOICE_RELEASE="v1.0-voice"

echo -e "${GREEN}🤖 Pi Local Assistant Setup Script${NC}"

# 1. Install System Dependencies (The "Hidden" Requirements)
echo -e "${YELLOW}[1/8] Installing System Tools (apt)...${NC}"
sudo apt update
sudo apt install -y python3-tk python3-dev python3-venv libasound2-dev portaudio19-dev liblapack-dev libblas-dev cmake build-essential espeak-ng git curl wget

# 2. Create Folders
echo -e "${YELLOW}[2/8] Creating Folders...${NC}"
mkdir -p piper
mkdir -p voices # Added for custom BMO models
mkdir -p sounds/greeting_sounds
mkdir -p sounds/thinking_sounds
mkdir -p sounds/ack_sounds
mkdir -p sounds/error_sounds
mkdir -p faces/idle
mkdir -p faces/listening
mkdir -p faces/thinking
mkdir -p faces/speaking
mkdir -p faces/error
mkdir -p faces/warmup

# 3. Build Whisper.cpp (Speech-to-Text)
echo -e "${YELLOW}[3/8] Building Whisper.cpp (this takes a few minutes)...${NC}"
if [ ! -x "whisper.cpp/build/bin/whisper-cli" ]; then
    if [ ! -d "whisper.cpp" ]; then
        git clone --depth 1 --branch "$WHISPER_TAG" https://github.com/ggml-org/whisper.cpp.git
    fi
    cmake -S whisper.cpp -B whisper.cpp/build -DCMAKE_BUILD_TYPE=Release
    cmake --build whisper.cpp/build -j"$(nproc 2>/dev/null || echo 4)" --config Release --target whisper-cli
else
    echo "✅ Whisper already built."
fi
if [ ! -f "whisper.cpp/models/ggml-base.en.bin" ]; then
    (cd whisper.cpp && bash ./models/download-ggml-model.sh base.en)
fi
if [ ! -x "whisper.cpp/build/bin/whisper-cli" ] || [ ! -f "whisper.cpp/models/ggml-base.en.bin" ]; then
    echo -e "${RED}❌ Whisper setup failed. The agent will not be able to understand speech.${NC}"
fi

# 4. Download Piper (Architecture Check)
echo -e "${YELLOW}[4/8] Setting up Piper TTS...${NC}"
ARCH=$(uname -m)
if [ ! -x "piper/piper" ]; then
    if [ "$ARCH" == "aarch64" ]; then
        # FIXED: Using the specific 2023.11.14-2 release known to work on Pi
        wget -O piper.tar.gz https://github.com/rhasspy/piper/releases/download/2023.11.14-2/piper_linux_aarch64.tar.gz
        tar -xvf piper.tar.gz -C piper --strip-components=1
        rm piper.tar.gz
    else
        echo -e "${RED}⚠️  Not on Raspberry Pi (aarch64). Skipping Piper download.${NC}"
    fi
else
    echo "✅ Piper already installed."
fi

# 5. Download Voice Models
echo -e "${YELLOW}[5/8] Downloading Voice Models...${NC}"
# Default Piper voice (fallback if the BMO voice is missing)
cd piper
[ -f en_GB-semaine-medium.onnx ] || wget -O en_GB-semaine-medium.onnx https://huggingface.co/rhasspy/piper-voices/resolve/v1.0.0/en/en_GB/semaine/medium/en_GB-semaine-medium.onnx
[ -f en_GB-semaine-medium.onnx.json ] || wget -O en_GB-semaine-medium.onnx.json https://huggingface.co/rhasspy/piper-voices/resolve/v1.0.0/en/en_GB/semaine/medium/en_GB-semaine-medium.onnx.json
cd ..

# Custom BMO voice, pinned to its release (the "latest" release is the 3D enclosure files)
echo -e "${YELLOW}Downloading custom BMO voice...${NC}"
for f in bmo.onnx bmo.onnx.json; do
    if [ ! -f "voices/$f" ]; then
        curl -fL -o "voices/$f" "https://github.com/brenpoly/be-more-agent/releases/download/$VOICE_RELEASE/$f" \
            || { rm -f "voices/$f"; echo -e "${RED}❌ Could not download $f. The default voice will be used.${NC}"; }
    fi
done

# 6. Install Python Libraries
echo -e "${YELLOW}[6/8] Installing Python Libraries...${NC}"
# Check if venv exists, if not create it
if [ ! -d "venv" ]; then
    python3 -m venv venv
fi
source venv/bin/activate
pip install --upgrade pip
# Force rebuild sounddevice to link against the newly installed PortAudio dev libraries
pip install --force-reinstall --no-cache-dir sounddevice
pip install -r requirements.txt

# 7. Pull AI Models
echo -e "${YELLOW}[7/8] Checking AI Models...${NC}"
if command -v ollama &> /dev/null; then
    ollama pull gemma3:1b
    ollama pull moondream
else
    echo -e "${RED}❌ Ollama not found. Please install it manually.${NC}"
fi

# 8. Wake word + desktop launcher
echo -e "${YELLOW}[8/8] Final touches...${NC}"
# The repo ships a "Hey BMO" wakeword.onnx. Only fall back to "Hey Jarvis" if it is missing.
if [ ! -f "wakeword.onnx" ]; then
    echo -e "${YELLOW}wakeword.onnx missing, downloading the 'Hey Jarvis' wake word instead...${NC}"
    curl -fL -o wakeword.onnx https://github.com/dscripka/openWakeWord/raw/main/openwakeword/resources/models/hey_jarvis_v0.1.onnx
fi

# Install a menu launcher pointing at this folder (the template assumes /home/pi/be-more-agent)
chmod +x start_agent.sh
mkdir -p ~/.local/share/applications
sed "s#/home/pi/be-more-agent#$(pwd)#g" be-more-agent.desktop > ~/.local/share/applications/be-more-agent.desktop

echo -e "${GREEN}✨ Setup Complete! Run 'source venv/bin/activate' then 'python agent.py'${NC}"
