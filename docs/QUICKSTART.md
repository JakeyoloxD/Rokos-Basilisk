# Workbench quick start (the short version)

You need **three** things installed first. If they're already there, skip to step 4.

1. **Docker Desktop** (Windows/Mac) or **Docker Engine** (Linux). Install it, open it, let it finish starting.
   - Download: https://www.docker.com/products/docker-desktop/
2. **git**. Windows/Mac: comes with the tools above or from https://git-scm.com/downloads. Linux: `sudo apt install git`.
3. **(Only if you have an NVIDIA GPU and want to use it)** the NVIDIA Container Toolkit. Without it everything still works, just slower on the CPU. The script will tell you if it's missing.

Then:

4. Open a terminal and run:

   ```bash
   git clone https://github.com/JakeyoloxD/Rokos-Basilisk
   cd Rokos-Basilisk
   ./up.sh
   ```

   On Windows, run that inside **WSL** (Ubuntu), or in Git Bash.

5. Wait. The first run downloads the model and the engines (can be 20–40 min and a lot of disk). It only does this once.

6. When it finishes it prints two things:
   - a web address for the **pentest console**: http://localhost:8790
   - how to **talk to the assistant**:
     ```bash
     docker compose exec workbench hermes
     ```

That's it. Nothing to configure, no keys, no accounts. The assistant runs entirely on your machine.

---

### If something goes wrong

- **"Docker is not running"** — open Docker Desktop and wait for it to say *Running*, then re-run `./up.sh`.
- **It's slow** — if you have an NVIDIA GPU, install the NVIDIA Container Toolkit (the script prints the link) and re-run. Otherwise it's running on the CPU, which works but is slower.
- **Start it again later** — `./up.sh` again. It keeps its settings.
- **Stop it** — `docker compose down`.

Anything else, send the last ~20 lines the terminal printed to whoever set this up.
