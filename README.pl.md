# Fabryka systemów dla Jetson TK1

[English](README.md) | **Polski**

Repozytorium buduje dwa eksperymentalne systemy Debian 12 (`armhf`) dla
NVIDIA Jetson TK1. Fabryki działają na runnerach GitHub Actions i publikują
oddzielne obrazy rozruchowe oraz obraz głównego systemu plików (rootfs).
U-Boot ładuje kernel z SD, eMMC lub przez sieć. W wersji Live cały system
działa z SD. Pozostałe obrazy korzystają z pierwszej partycji SATA (`/dev/sda1`) jako `/`.

## Dostępne warianty

| Wariant | Kernel i grafika | Obliczenia GPU | Uwagi |
| --- | --- | --- | --- |
| **NVIDIA** | L4T 21.8, kernel 3.10.40 i biblioteki Tegra | CUDA 6.5; bez OpenCL | XFCE przez fbdev bez akceleracji X11; stary i niewspierany kernel |
| **Mainline** | Linux 6.12 LTS, Nouveau i Mesa | Bez CUDA i OpenCL | Nowoczesny kernel, niższa wydajność GPU |

Wybierz **NVIDIA**, jeśli aplikacja wymaga CUDA 6.5. Do nowszych sterowników
USB, sieci bezprzewodowych i kontenerów wybierz **Mainline**. Następnie wybierz
sposób instalacji z tabeli. Oba warianty obsługują te same metody. Używaj
plików z jednego wariantu i jednego wydania, aby moduły na SSD pasowały do kernela.

### Który obraz pobrać?

| Sytuacja | Przygotowanie | Czego wymaga kolejny start |
| --- | --- | --- |
| Praca bez SSD | [Live SD](#live-sd) z `*-live-sd.img.xz` | Tylko karta SD. Bez swapu. |
| Debian na wewnętrznej eMMC | [Instalacja z Live SD](#instalacja-z-pulpitu-live) na istniejącej partycji APP z ext4 | Karta Live SD do rozruchu. Bez swapu. |
| Pusty SSD, bez USB i sieci | [Pełna karta instalacyjna](#instalacja-z-jednej-karty-sd) z `*-installer-full-sd.img.xz` | Ta sama karta SD i SSD. Domyślnie na karcie zostaje kopia instalacyjna. |
| Instalacja z pendrive’a | [Karta instalacyjna USB](#instalacja-offline-z-usb) z `*-installer-sd.img.xz` i pendrive FAT32 z `*-rootfs.ext4.xz` | Ta sama karta SD i SSD. Odłącz pendrive. |
| SSD już zawiera zgodny rootfs | [Zwykła karta SD](#przygotowanie-nośnika-boot) z `*-boot-sd.img.xz` | Karta SD i SSD. Brak menu instalacji USB. |
| Ręczne przygotowanie SSD na Linuksie | [Zapisz rootfs na pierwszej partycji SSD](#przygotowanie-rootfs-sata), a `*-boot-sd.img.xz` na całej karcie | Karta SD i SSD |
| Istniejąca partycja rozruchowa SD lub eMMC | Wgraj `*-boot.ext2.xz` na tę partycję albo rozpakuj `*-boot-files.tar.xz` w jej katalogu głównym. Przygotuj też SSD. | SSD i wybrana partycja rozruchowa. Przy starcie z eMMC karta SD jest zbędna. |
| Rozruch sieciowy PXE | Rozpakuj `*-pxe.tar.xz` na serwerze TFTP. Rootfs na SSD przygotuj ręcznie lub przez instalator HTTP/HTTPS. | SSD i serwer TFTP przy każdym starcie PXE |

**Tylko `installer-full-sd` zawiera skompresowany rootfs.** System po instalacji
działa z SSD. Gdy pojawia się
`ALERT! /dev/sda1 does not exist`, sprawdź w konsoli initramfs wynik
`cat /proc/partitions` i `blkid`. Jeśli brakuje całego dysku `sda`, sprawdź
zasilanie i przewód SATA. Jeśli widać dysk, sprawdź jego pierwszą partycję.

### Minimalna pojemność karty SD

Dla **NVIDIA** i **Mainline** obowiązują te same zasady. Przy domyślnej
partycji `BOOT` 512 MiB wybierz kartę według sposobu instalacji.

| Sposób rozruchu | Wymagane miejsce | Zalecana karta SD |
| --- | --- | --- |
| Live SD (`*-live-sd.img.xz`) | Domyślnie 14 849 MiB. Przy karcie 16 GB sprawdź rzeczywistą pojemność. | **32 GB lub większa** |
| Zwykły start (`*-boot-sd.img.xz`) | 514 MiB na całej karcie | **1 GB lub większa** |
| Instalacja z USB (`*-installer-sd.img.xz`) | 514 MiB na całej karcie. Rootfs znajduje się na pendrivie. | **1 GB lub większa** |
| Instalacja z samej SD (`*-installer-full-sd.img.xz`) | 513 MiB + rozmiar `TK1RECOVERY`, zależny od wariantu i wydania | **4 GB lub większa** |
| Istniejąca partycja SD (`*-boot.ext2.xz`) | Co najmniej 512 MiB na partycji rozruchowej | **1 GB lub większa** |
| Kopiowanie plików na SD (`*-boot-files.tar.xz`) | Wolne miejsce na rozpakowane pliki. Zalecana partycja 512 MiB. | **1 GB lub większa** |
| Rozruch z eMMC lub przez PXE | Karta SD jest zbędna | — |

Dla pełnego instalatora **4 GB to zalecenie**. Dokładne minimum dla danego
wydania to rozmiar obrazu po rozpakowaniu. Sprawdzisz go poleceniem
`xz -l *.img.xz` w kolumnie `Uncompressed`. Jeśli chcesz zachować kopię
instalacyjną i utworzyć osobną partycję `TK1DATA`, dolicz co najmniej 64 MiB
wolnego miejsca na karcie.

### Wyposażenie systemu

Oba warianty zawierają Debian 12, XFCE, SSH, DHCP, konsolę szeregową i Docker CE.
Do przeglądania partycji uruchom GParted z menu XFCE. Procesy, obciążenie
procesora i zużycie RAM sprawdzisz w menedżerze zadań XFCE lub w `htop`.

Wi-Fi skonfigurujesz przez aplet NetworkManager na panelu XFCE lub przez
`sudo nmtui` w terminalu. Polecenie `nmcli device status` pokazuje interfejsy,
a `rfkill list` blokady radia. Ethernetem nadal zarządza systemd-networkd.
Oba obrazy zawierają niewolne firmware Debiana dla kart Realtek, Atheros,
Broadcom, Intel, Marvell Libertas i ZD1211. Każda karta wymaga też sterownika
w kernelu.

W obrębie wydania Live, instalatory, SATA i PXE używają tego samego głównego
kernela. Wariant NVIDIA kompiluje `3.10.40-tk1-custom` ze [źródeł L4T R21.8](https://developer.nvidia.com/linux-tegra-r218)
za pomocą GCC 4.9.4 na x86-64. W menu SD jest też **NVIDIA stock L4T - recovery**
z własnymi modułami i initramfs. Na karcie Live uruchamia system z SD,
a na zwykłej karcie BOOT i instalacyjnej wymaga systemu na SATA.

Mainline uruchamia Dockera ze sterownikiem `overlay2`. Własny kernel NVIDIA
ma kontroler `devices`, most sieciowy i veth. Obraz NVIDIA wybiera legacy
iptables, bo L4T 3.10 nie obsługuje domyślnego backendu nft z Debiana.
Docker startuje automatycznie ze sterownikiem `vfs`. Kernel fabryczny
nie ma kontrolera `devices` wymaganego przez silnik. Stan sprawdzisz przez
`systemctl status docker.service docker.socket` i `sudo docker info`.
Pobieranie obrazów wymaga połączenia sieciowego, trasy DHCP i działającego DNS.

Oba główne kernele obsługują AX.25 z DAMA slave, NET/ROM, ROSE, MKISS, 6PACK,
BPQ Ethernet, TUN/TAP, PPS przez port szeregowy, karty dźwiękowe USB i popularne
przejściówki USB–UART. Sprawdź `sudo modprobe ax25`, `sudo modprobe mkiss`
i `sudo modprobe pps-ldisc`. Dla odbiornika GPS z sygnałem PPS użyj
`ldattach PPS` na osobnym porcie szeregowym i `ppstest` na utworzonym urządzeniu
PPS. Pozostaw port konsoli TK1 wolny. Mainline zawiera też sterowniki kart Wi-Fi Realtek,
pamięci masowej USB, kart dźwiękowych USB, adapterów szeregowych USB oraz
tunerów RTL2832U używanych jako RTL-SDR.

Dla sieci HAMNET kernel mainline obsługuje natywny mesh Wi-Fi 802.11s,
BATMAN-adv (BATMAN IV/V, BLA, DAT i optymalizację multicastu) oraz VLAN 802.1Q.
W obrazie znajduje się też `batctl`. Przed budową węzła sprawdź, czy karta
udostępnia tryb `mesh point`:

```bash
iw list
```

Przykładowe utworzenie interfejsu (częstotliwość i szerokość kanału dobierz
zgodnie z pozwoleniem, bandplanem i konfiguracją lokalnej sieci HAMNET):

```bash
frequency_mhz=2412  # zmień zgodnie z lokalnym bandplanem HAMNET
sudo iw phy phy0 interface add mesh0 type mp
sudo ip link set mesh0 up
sudo iw dev mesh0 mesh join HAMNET freq "$frequency_mhz" HT20
sudo modprobe batman-adv
sudo batctl meshif bat0 interface add mesh0
sudo ip link set bat0 up
```

Nie każdy układ Realtek i nie każdy jego firmware wspiera tryb mesh lub
jednoczesną pracę interfejsów station/mesh; wynik `iw list` jest rozstrzygający.

### Znak wywoławczy

Domyślny znak AX.25 to neutralny `N0CALL`. Jest zapisany w
`/etc/default/tk1-hamradio` oraz jako znak portu `radio` w
`/etc/ax25/axports`. Aby zmienić go po instalacji, uruchom na Jetsonie:

```bash
new_callsign=SQ7MRU  # tutaj wpisz swój znak zamiast N0CALL
sudo tk1-set-callsign "$new_callsign"
cat /etc/default/tk1-hamradio
cat /etc/ax25/axports
```

Dozwolony jest znak bazowy do sześciu znaków oraz opcjonalny SSID od `-0` do
`-15`, na przykład `SQ7MRU-7`. Po zmianie ponownie podłącz port KISS albo
zrestartuj usługi AX.25. `MESH_ID=HAMNET` pozostaje wspólne dla wszystkich
węzłów mesh i nie powinno być zastępowane indywidualnym znakiem.

Tuner RTL2832U może działać jako urządzenie DVB-T sterowane przez kernel albo
bezpośrednio przez `librtlsdr`, ale nie w obu trybach jednocześnie. Domyślnie
aktywny jest DVB-T. Tryb można przełączyć poleceniami:

```bash
sudo tk1-rtl2832-mode sdr  # rtl_test, rtl_fm, rtl_tcp itd.
sudo tk1-rtl2832-mode dvb  # powrót do kernelowego DVB-T
tk1-rtl2832-mode status
```

Tryb SDR tworzy blacklistę dla `dvb_usb_rtl28xxu`, `rtl2832_sdr`, `rtl2832` i
`rtl2830`. Po przełączeniu odłącz i ponownie podłącz tuner. Konstrukcja
`sudo echo ... > /etc/modprobe.d/...` jest niepoprawna, ponieważ przekierowanie
nie działa z uprawnieniami `sudo`; przy ręcznej konfiguracji użyj `sudo tee`.

> [!WARNING]
> Obrazy hybrydowe nie są oficjalnymi wydaniami NVIDIA ani Debiana. Stos
> graficzny NVIDIA z epoki Ubuntu 14.04 może być niezgodny ABI ze współczesnymi
> pakietami Debiana. Udany workflow potwierdza budowę, ale nie działanie
> grafiki, CUDA lub Dockera na urządzeniu.

## Uruchamianie fabryki

W zakładce **Actions** wybierz ręcznie uruchamiany workflow:

- **Jetson TK1 OS Factory - NVIDIA L4T** — L4T 21.8 i CUDA 6.5.
- **Jetson TK1 OS Factory - Mainline** — wybrany kernel 6.12.x; domyślnie
  `6.12.123`.

Parametry określają początkowy rozmiar systemu plików root, opcjonalny tag Release i publikację
GitHub Release. Bez publikacji wyniki są dostępne jako artefakt workflow przez
14 dni. Standardowa budowa tworzy:

```text
jetson-tk1-<variant>-debian12-boot-sd.img.xz
jetson-tk1-<variant>-debian12-installer-sd.img.xz
jetson-tk1-<variant>-debian12-installer-full-sd.img.xz
jetson-tk1-<variant>-debian12-live-sd.img.xz
jetson-tk1-<variant>-debian12-boot.ext2.xz
jetson-tk1-<variant>-debian12-rootfs.ext4.xz
jetson-tk1-<variant>-debian12-boot-files.tar.xz
jetson-tk1-<variant>-debian12-pxe.tar.xz
jetson-tk1-<variant>-debian12-manifest.txt
SHA256SUMS
```

### Co zrobić z wygenerowanymi plikami

Do normalnej dystrybucji pozostaw te pliki jako zasoby GitHub Release. Artefakt
workflow jest kopią tymczasową, używaną między jobami oraz wtedy, gdy publikacja
Release jest wyłączona. GitHub Packages nie jest tu używane, ponieważ obsługuje
formaty menedżerów pakietów oraz obrazy Docker/OCI, a nie surowe obrazy dysków
lub systemów plików.

Po pobraniu z zakładki **Actions** najpierw rozpakuj ZIP artefaktu. Przy
pobieraniu z **Releases** umieść wszystkie pliki danego wydania w jednym
katalogu. Przed zapisem na jakikolwiek nośnik sprawdź ich integralność:

```bash
sha256sum -c SHA256SUMS
```

Wybierz jedną metodę rozruchu. Pełny obraz SD zawiera już plik rootfs.

| Wygenerowany plik | Przeznaczenie i następny krok |
| --- | --- |
| `*-rootfs.ext4.xz` | Skopiuj na pendrive do instalacji offline albo zapisz na partycji `/dev/sda1` dysku SATA. |
| `*-installer-sd.img.xz` | Karta SD z menu instalacji z USB i zwykłym startem z SATA. |
| `*-live-sd.img.xz` | Pełny Debian z trwałym zapisem na SD. Działa bez SSD i instalatora. |
| `*-installer-full-sd.img.xz` | Samowystarczalny instalator SD, kopia do odzyskiwania systemu i rozruch z SATA. |
| `*-boot-sd.img.xz` | Pliki startowe na SD, ale główny system plików pozostaje na SATA (`/dev/sda1`). Wymaga SSD. Zapisz na całym urządzeniu. |
| `*-boot.ext2.xz` | Zapisz na istniejącej dedykowanej partycji boot; jej zawartość zostanie zastąpiona. |
| `*-boot-files.tar.xz` | Alternatywa bez formatowania: rozpakuj pliki na przygotowanej partycji boot. |
| `*-pxe.tar.xz` | Drzewo TFTP z osobnym menu zwykłego startu i instalacji rootfs na SATA. |
| `*-manifest.txt` | Metadane buildu do identyfikacji i diagnostyki; tego pliku się nie flashuje. |
| `SHA256SUMS` | Sumy kontrolne wszystkich wygenerowanych plików. |

### Live SD

Wybierz `jetson-tk1-nvidia-debian12-live-sd.img.xz` lub
`jetson-tk1-mainline-debian12-live-sd.img.xz`. Sprawdź SHA256SUMS i rozmiar
po rozpakowaniu poleceniem `xz -l`. **Zapis obrazu usuwa całą zawartość karty.**
Nagraj obraz na całą SD programem obsługującym XZ i uruchom kartę przez U-Boot.

Pierwsza partycja BOOT (ext2, domyślnie 512 MiB) jest montowana w `/boot/uboot`.
Druga partycja TK1LIVE (ext4) zawiera system i zachowuje zmiany. U-Boot przekazuje
jej UUID do kernela. Przy pierwszym starcie Debian rozszerza drugą partycję i ext4
do końca karty. Jeśli kernel wymaga ponownego odczytu tablicy partycji po restarcie,
uruchom system ponownie. Skrypty Live pozostawiają SATA i eMMC bez zmian.
System nie włącza pliku swap, partycji wymiany ani zram. Przy 2 GB RAM
unikaj zadań wymagających dużej ilości pamięci.

Zaloguj się lokalnie jako `debian` z hasłem `debian`. Live SD nie wymusza
zmiany hasła podczas logowania. Ustaw własne hasło poleceniem `passwd`.
System startuje bez czekania na Ethernet. SSH jest domyślnie wyłączone na Live SD.
Po zmianie hasła możesz włączyć SSH poleceniem `sudo systemctl enable --now ssh`.
Przy pierwszym uruchomieniu usługi system wygeneruje klucze hosta.

W obu wariantach podłącz monitor przed startem i wpisz `startx` w lokalnej
konsoli HDMI, aby uruchomić XFCE. Po wylogowaniu wrócisz do konsoli.
UART pozostaje dostępny do diagnostyki. Mainline używa Nouveau/Mesa i libinput
z automatycznym wyborem trybu obrazu. NVIDIA używa fbdev na `/dev/fb1`
z preferowaną rozdzielczością 1280×720. Sterownik X z L4T 21.8 odrzuca
ABI 25.2 serwera Xorg w Debianie 12, dlatego GLX jest wyłączone. Grupa
`video` daje użytkownikowi `debian` dostęp do urządzeń CUDA.

Na testowanym TK1 sterownik CUDA wykrył GK20A. Kopiowanie 4 KiB do GPU
i z powrotem zachowało dane. W osobnym teście `cuMemsetD8` zwróciło sukces,
ale po synchronizacji odczytane bajty różniły się od oczekiwanych.
Przed użyciem CUDA sprawdź poprawność wyników swojej aplikacji.

Sprawdź, czy `/` jest na SD, czy rozszerzenie się powiodło i czy lista swapu
jest pusta. Do diagnostyki SATA służą też `sudo fdisk -l`, `lsscsi`, `smartctl` i `hdparm`.

```sh
findmnt /
lsblk -o NAME,SIZE,TYPE,FSTYPE,LABEL,MOUNTPOINT
systemctl status tk1-grow-rootfs.service
swapon --show
```

Na świeżo nagranej karcie U-Boot uruchamia **Debian 12 Live SD** po 10 sekundach.
Jeśli menu nie pojawia się na HDMI, użyj konsoli szeregowej (115200 8N1).
W razie paniki przy `run-init` wybierz **Live SD - diagnostic shell before run-init**.
Sprawdź `cat /proc/cmdline`, `cat /proc/mounts` i `ls -l /root/sbin/init`.
Polecenie `exit` wznawia start.

#### Instalacja z pulpitu Live

Na obu obrazach Live otwórz **Instalacja na SATA lub eMMC** na pulpicie XFCE
albo wpisz `tk1-install` jako `debian`. Enter anuluje wybór. Oba warianty
wymagają wpisania potwierdzenia. Karta SD pozostaje potrzebna do rozruchu
i powrotu do Live. Zrób kopię danych i zamknij aplikacje przed kopiowaniem.
**Wybór SATA po potwierdzeniu kasuje cały SSD.**

Dla eMMC zacznij od `sudo tk1-install-to-emmc --check`. Skrypt wymaga jednej
wewnętrznej pamięci eMMC z odmontowaną pierwszą partycją GPT o nazwie `APP`,
sprawnym ext4, unikalnym UUID i miejscem na dane Live oraz 1 GiB zapasu.
Uruchom `sudo tk1-install-to-emmc` i wpisz wyświetloną frazę `INSTALL-EMMC`.
Skrypt tworzy katalog `/tk1-debian` na APP. Jeśli katalog już istnieje,
przerywa pracę. Zachowuje tablicę partycji, dotychczasowy system i bootloader.
Nie tworzy swapu. Po sukcesie uruchom TK1 ponownie z włożoną SD. Domyślny
wpis przez initramfs montuje nowy katalog jako `/`. W razie problemu wybierz
Live SD w menu. Sprawdź `findmnt /` i `swapon --show`. Ten tryb jest eksperymentalny.

#### Przeniesienie działającego Live SD na SATA

Oba obrazy Live zawierają `tk1-install-to-sata`. Podłącz SSD do portu
SATA przy wyłączonej płytce. Uruchom Live i sprawdź dysk bez zapisu.

```sh
sudo tk1-install-to-sata --check
```

Sprawdź model, numer seryjny i pojemność. Program wymaga jednego wolnego
dysku SATA. Pomija USB, SD i eMMC. **Po potwierdzeniu skasuje wszystkie
partycje na wskazanym dysku SATA.** Zrób kopię danych. Zatrzymaj kontenery,
bazy danych i inne procesy zapisujące pliki. Kopiowanie działa na bieżącym
systemie i nie tworzy migawki. Następnie uruchom polecenie instalacji.

```sh
sudo tk1-install-to-sata
```

Wpisz dokładnie potwierdzenie wyświetlone dla wybranego urządzenia, np.
`ERASE-SATA /dev/sda`. Program tworzy GPT i jedną partycję ext4, kopiuje
system, zainstalowane pakiety, konta, klucze SSH, konfigurację i dane użytkowników.
Pomija inne zamontowane systemy plików oraz zawartość `/tmp` i `/run`.
Na SSD tworzy nowy `/etc/fstab`. Własne punkty montowania dodaj ponownie.
Przy obsłudze swapu w kernelu i co najmniej 6 GiB wolnego miejsca po skopiowaniu
systemu powstaje plik `/swapfile` o rozmiarze 4 GiB wyłącznie na SSD.

Po komunikacie o sukcesie pozostaw SD w slocie i wykonaj `sudo reboot`.
Po migracji domyślny wpis to **Debian 12 SATA**. Initramfs czeka do 10 sekund
na UUID zainstalowanego SSD. Jeśli go nie wykryje, uruchamia Live SD bez swapu.
Aby wymusić start z karty przy podłączonym SSD, wybierz **Debian 12 Live SD**
w ciągu 10 sekund. Wybierz ten wpis również wtedy, gdy SSD jest widoczny,
ale system na nim nie działa, albo gdy wersje kernela na SD i SSD się różnią.
Automatyczny powrót na SD używa kernela i initramfs z wpisu SATA.
Oba systemy używają tej samej partycji BOOT. Późniejsze zmiany danych
na SSD i SD nie są synchronizowane. Sprawdź `findmnt /` i `swapon --show`.

### Instalacja z jednej karty SD

Potrzebujesz Jetsona TK1 z działającym U-Boot, karty SD i SSD SATA.
Wybierz **jeden** plik z wydania, które zawiera pełny instalator.

| Wariant | Plik do nagrania na całą kartę |
| --- | --- |
| NVIDIA | `jetson-tk1-nvidia-debian12-installer-full-sd.img.xz` |
| Mainline | `jetson-tk1-mainline-debian12-installer-full-sd.img.xz` |

1. Zrób kopię danych z SD i SSD. Sprawdź sumę pobranego pliku w `SHA256SUMS`.
   Nagraj obraz na całą kartę programem obsługującym XZ. **Zapis usuwa zawartość
   karty.** Przy doborze pojemności uwzględnij rozmiar obrazu po rozpakowaniu
   (sprawdzisz go poleceniem `xz -l`). Nie formatuj partycji proponowanych przez Windows.
2. Włóż kartę, podłącz SSD i odłącz pozostałe pamięci USB. Włącz TK1.
   W ciągu 10 sekund wybierz **INSTALL from SD - ERASE SATA SSD** w U-Boot.
   Bez wyboru uruchomi się próba startu z SSD. Jeśli menu nie widać na HDMI,
   użyj konsoli szeregowej 115200 8N1.
3. Instalator montuje `TK1RECOVERY` tylko do odczytu i sprawdza SHA-256
   skompresowanego rootfs względem wartości zapisanej w menu na `BOOT`.
   Sprawdź wyświetlony model i rozmiar SSD. Wybierz przyszły układ karty.
4. **Dopiero wpisanie `ERASE-SATA` zezwala na usunięcie wszystkich danych
   z dysku SATA.** Instalator tworzy GPT i jedną partycję, rozpakowuje na nią
   rootfs, sprawdza ext4 i rozszerza go. Po komunikacie naciśnij Enter.
   Pozostaw kartę w Jetsonie i pozwól mu wystartować z domyślnej pozycji.

```mermaid
flowchart TD
  A["Pełny obraz SD"] --> B["U-Boot z eMMC czyta BOOT"]
  B --> C{"Wybór w menu"}
  C -->|Domyślnie| D["Debian z SSD"]
  C -->|Instalacja z SD| E{"Jedno źródło, jeden SSD i poprawna suma?"}
  E -->|Nie| F["Przerwanie przed zapisem SSD"]
  E -->|Tak| G["Wybór układu karty"]
  G --> H{"Wpisano ERASE-SATA?"}
  H -->|Nie| F
  H -->|Tak| I["Zapis rootfs na SSD i restart"]
  I --> D
  D --> J{"Udany start i zgodna karta?"}
  J -->|Nie| K["Bez automatycznej zmiany partycji SD"]
  J -->|Tak| L["Finalizacja zgodnie z wyborem"]
```

#### Dwa układy karty po instalacji

| Wybór przed zapisem SSD | Co stanie się po uruchomieniu Debiana |
| --- | --- |
| **Enter** (zalecane) | Zachowuje `TK1RECOVERY` na drugiej partycji. Z wolnego miejsca tworzy trzecią partycję `TK1DATA`, jeśli zostało co najmniej 64 MiB. |
| **`ERASE-RECOVERY`** | Rozszerza drugą partycję do końca karty i **formatuje ją**, usuwając lokalny instalator. W menu zostają start z SSD, instalacja z USB i konsola ratunkowa. |

```mermaid
flowchart TB
  SD["Karta SD po nagraniu"] --> P1["p1 BOOT · ext2 · 512 MiB"]
  SD --> P2["p2 TK1RECOVERY · ext4 · rootfs.ext4.xz"]
  P1 --> BOOT["Zawsze pozostaje pod /boot/uboot"]
  P2 -->|Enter| KEEP["p2 zostaje do ponownej instalacji"]
  KEEP --> P3["p3 TK1DATA z wolnego miejsca"]
  P2 -->|ERASE-RECOVERY| DATA["p2 TK1DATA zamiast kopii"]
  P3 --> M["/mnt/sdcard"]
  DATA --> M
  SSD["SSD SATA"] --> ROOT["sda1 ext4 · / oraz /swapfile"]
```

Rozmiar `TK1RECOVERY` zależy od skompresowanego rootfs. Zawiera też
`SHA256SUMS` i `manifest.txt`. Kopia odtwarza system z wydania, bez późniejszych
plików użytkownika. Przy ponownej instalacji wykrycie trzeciej partycji
wyłącza opcję kasowania kopii. Rozpoznana `TK1DATA` jest ponownie montowana
bez formatowania. Nierozpoznana trzecia partycja zatrzymuje finalizację.

#### Jak sprawdzić zakończenie

Po osiągnięciu `multi-user.target` i zakończeniu obsługi swapu timer uruchamia
`tk1-finalize-sd.service`. Usługa sprawdza źródło `/`, identyfikator fizycznej
karty (CID), zgodność wydania i układ partycji. Przy konwersji ponownie
weryfikuje sumę rootfs. Nie wyłączaj zasilania w trakcie tej operacji.
Usługa dodaje `TK1DATA` do `fstab` po UUID, skraca czas oczekiwania do
3 sekund i zmienia znacznik `/boot/tk1-sd-pending` na `/boot/tk1-sd-done`.
Swap pozostaje na SSD na zasadach opisanych niżej.

```bash
journalctl -b -u tk1-finalize-sd.service
lsblk -o NAME,SIZE,FSTYPE,LABEL,MOUNTPOINTS
findmnt --mountpoint /mnt/sdcard
ls /boot/tk1-sd-*
```

Jeśli Debian nie wystartuje, kopia na SD pozostaje dostępna. Jeśli finalizacja
zostanie przerwana, sprawdź log i układ partycji przed kolejnym uruchomieniem.
Przy obecnym znaczniku `pending` system ponowi próbę przy starcie. Po
konwersji do DATA do ponownej instalacji użyj USB z pasującym rootfs lub
nagraj od nowa pełny obraz SD po zabezpieczeniu danych z karty.

### Instalacja offline z USB

Przykład dla NVIDIA. Do instalacji potrzebujesz dwóch plików z jednego wydania.

| Nośnik | Plik | Sposób zapisu |
| --- | --- | --- |
| SD | `jetson-tk1-nvidia-debian12-installer-sd.img.xz` | Nagraj obraz na całą kartę. Poprzednia zawartość karty zostanie usunięta. |
| USB | `jetson-tk1-nvidia-debian12-rootfs.ext4.xz` | Skopiuj jako plik na FAT32. |

Dla Mainline zamień `nvidia` na `mainline` w obu nazwach. Wydanie NVIDIA
`r9` nie zawiera instalatora SD. Suma SHA-256 zapisana w menu instalatora
musi odpowiadać plikowi na USB, nawet jeśli nazwy w kolejnych wydaniach są takie same.

1. Nagraj `*-installer-sd.img.xz` na całą kartę SD programem obsługującym XZ.
   Zwykły obraz `*-boot-sd.img.xz` nie zawiera menu instalacji.
2. Użyj partycji FAT32 z etykietą `TK1INSTALL`. Do katalogu głównego pendrive’a
   skopiuj `*-rootfs.ext4.xz` z **tego samego buildu**, bez zmiany nazwy ani
   rozpakowywania. Skompresowany plik musi być mniejszy niż 4 GiB.
3. Uruchom TK1 z kartą SD, pendrive’em i SSD SATA. W menu U-Boot wybierz
   **INSTALL from USB**. Domyślna opcja uruchamia istniejący system.
   Jeśli menu nie widać na HDMI, użyj konsoli szeregowej.
4. Instalator szuka dokładnie jednego dysku SATA i jednej partycji USB
   z etykietą `TK1INSTALL`. Montuje USB tylko do odczytu. Podczas instalacji
   SSD może mieć nazwę `/dev/sdb`. Sprawdź model i pojemność SSD.
   **Wpisanie `ERASE-SATA` usuwa wszystkie dane z tego dysku.**
   Instalator sprawdza SHA-256 przed zmianą partycji,
   tworzy jedną partycję GPT i rozszerza ext4. Pomiń ręczne przygotowanie SSD.
5. Po komunikacie odłącz pendrive i pozostaw kartę instalacyjną w TK1 do
   zwykłego rozruchu. SSD powinien być wtedy widoczny jako `/dev/sda`.
   Przy pierwszym starcie system utworzy `/swapfile` na SSD, jeśli wystarczy
   miejsca i kernel obsługuje swap.

### Co zostaje na karcie po instalacji?

**Zostaw kartę instalacyjną w Jetsonie.** Po komunikacie o zakończeniu
odłącz USB i naciśnij Enter. Nie musisz nagrywać `*-boot-sd.img.xz` po
instalacji. U-Boot w eMMC pozostaje bez zmian. Przy pierwszym restarcie
menu czeka 10 sekund. Po zamontowaniu zgodnej karty w Debianie usługa
`tk1-boot-menu.service` skraca ten czas do 3 sekund przy kolejnych startach.

| Pozycja menu karty instalacyjnej | Działanie |
| --- | --- |
| `Debian 12` | Opcja domyślna. Ładuje kernel, initramfs i DTB z karty, a następnie uruchamia system z SSD. |
| `Previous - Debian 12` | Po aktualizacji uruchamia poprzedni zestaw plików rozruchowych z tym samym systemem na SSD. |
| `INSTALL from USB - ERASE SATA SSD` | Ponowna instalacja wymaga pendrive’a, zgodnej sumy i potwierdzenia `ERASE-SATA`. |
| `Rescue shell` | Otwiera konsolę initramfs przed zamontowaniem głównego systemu plików. |

Wszystkie trzy obrazy SD mają domyślnie partycję ext2 `BOOT` o rozmiarze 512 MiB.
U-Boot odczytuje ścieżki względem tej partycji. Po uruchomieniu Debiana
katalog `/boot` należy do SSD, a karta jest montowana **pod `/boot/uboot`**.

| Plik lub katalog widoczny w Debianie | Nośnik i rola |
| --- | --- |
| `/`, `/boot`, `/lib/modules` | SSD, system i moduły kernela |
| `/swapfile` | SSD, plik 4 GiB przy co najmniej 6 GiB wolnego miejsca i obsłudze swapu |
| `/boot/uboot/boot/zImage`, `/boot/uboot/boot/initrd.img` | SD, oryginalny kernel i initramfs instalatora i konsoli ratunkowej |
| `/boot/uboot/boot/tegra124-jetson-tk1.dtb` | SD, opis sprzętu |
| `/boot/uboot/boot/extlinux/extlinux.conf` i `/boot/uboot/extlinux/extlinux.conf` | SD, dwie kopie menu dla różnych ścieżek wyszukiwania U-Boot |

Sprawdź po starcie, z których urządzeń korzysta system.

```bash
lsblk -o NAME,SIZE,FSTYPE,LABEL,MOUNTPOINTS
findmnt -T /boot
findmnt --mountpoint /boot/uboot
swapon --show
```

Wpis `nofail` w `fstab` pozwala Debianowi kontynuować start, jeśli montowanie
karty się nie uda. U-Boot nadal potrzebuje jej wcześniej do odczytania kernela.

### Aktualizacja kernela i powrót do poprzedniej wersji

Po przebudowie initramfs Debian uruchamia `tk1-sync-boot`. Na wszystkich typach kart
SD skrypt sprawdza identyfikator buildu, zgodność obu kopii menu i dostępność
plików dla danej wersji kernela. Wymaga obrazu ARM zImage w `/boot/vmlinuz-<wersja>`,
`/boot/initrd.img-<wersja>`, DTB dla TK1 i katalogu `/lib/modules/<wersja>`.
Samo skopiowanie pliku do `/boot` nie uruchamia synchronizacji.

Skrypt zapisuje zmieniony zestaw w wolnym katalogu od `tk1-a` do `tk1-e`
w `/boot/uboot/boot`. Po migracji z Live każdy z systemów może zachować
własny poprzedni kernel. Po porównaniu kopii skrypt zmienia obie wersje menu.
Oryginalne pliki instalatora pozostają na karcie. Jeśli system przestanie
startować, wybierz **Previous**. Zachowaj moduły poprzedniego kernela w danym
systemie. Ten wybór dotyczy jednego rozruchu i nie cofa zmian w Debianie.

Po ręcznej zmianie plików lub pominięciu aktualizacji z powodu braku karty
sprawdź montowanie i podaj wersję kernela, którą chcesz ustawić jako domyślną.

```bash
findmnt --mountpoint /boot/uboot
ls /lib/modules
sudo tk1-sync-boot "$(uname -r)"  # przykład dla aktualnie uruchomionego kernela
```

Skrypt pomija eMMC, PXE bez karty oraz karty z innego buildu. Starsze karty
128 MiB nie są automatycznie powiększane. Aby korzystać z nowych funkcji,
przygotuj kartę i rootfs z tego samego nowego wydania.

### Budowanie lokalne

Ten sam zestaw artefaktów można zbudować lokalnie na 64-bitowym Debianie lub
Ubuntu. Skrypt sprawdza wymagane pakiety, doinstalowuje braki przez `apt`,
włącza emulację ARM QEMU, buduje rootfs i kernel oraz weryfikuje wynik tak jak
workflow GitHub Actions. Wymagane są `sudo`, dostęp do Internetu, obsługa
mountów loop i około 25 GiB wolnego miejsca.

```bash
# Linux 6.12.123 + Nouveau
bash ./scripts/build-local.sh mainline

# NVIDIA L4T 21.8 + CUDA 6.5
bash ./scripts/build-local.sh nvidia
```

Wyniki trafiają odpowiednio do `release/mainline/` lub `release/nvidia/`.
Parametry można zmienić, na przykład:

```bash
bash ./scripts/build-local.sh mainline \
  --kernel-version 6.12.123 \
  --rootfs-size-mib 14336 \
  --jobs 8 \
  --keep-work
```

Pełną listę opcji pokazuje `bash ./scripts/build-local.sh --help`. Nie uruchamiaj
skryptu z Git Bash ani bezpośrednio z Windows; użyj natywnego Linuxa lub maszyny
wirtualnej z dostępem do loop mountów. WSL może działać tylko wtedy, gdy jego
środowisko pozwala na `binfmt_misc`, chroot i montowanie urządzeń loop.

Archiwum boot zawiera `boot/zImage`, initramfs,
`tegra124-jetson-tk1.dtb` i `boot/extlinux/extlinux.conf`. Plik L4T
`tegra124-jetson_tk1-pm375-000-c00-00.dtb` jest publikowany pod wspólną nazwą
DTB. Konfiguracja używa `root=/dev/sda1 rootwait`; wariant NVIDIA zachowuje też
wymagane parametry pamięci i płyty Tegra. Pobierane źródła są weryfikowane
sumami kontrolnymi.

## Wymagania bootloadera

Obraz celowo **nie nadpisuje** bootloadera Jetsona. TK1 musi mieć U-Boot, który
odczytuje partycję ext2 oraz konfigurację extlinux z SD. Jest to zgodne z
założeniami [RobertCNelson/netinstall](https://github.com/RobertCNelson/netinstall/blob/master/hwpack/tegra124-jetson-tk1.conf),
gdzie bootloader znajduje się w pamięci urządzenia. Odpowiedni U-Boot można
zainstalować przez
[tegra-uboot-flasher-scripts](https://github.com/NVIDIA/tegra-uboot-flasher-scripts).
Nowszy U-Boot z
[instrukcji SQ7MRU](https://sq7mru.blogspot.com/2017/04/u-boot-kompilacja-i-instalowanie.html)
korzysta z tego flashera i jest zgodny z obrazami. Artefakt zawiera zarówno
`/boot/extlinux/extlinux.conf`, jak i `/extlinux/extlinux.conf`.

Przed pierwszym startem sprawdź przez konsolę szeregową 115200 8N1, czy karta
SD jest widoczna w `mmc list` i uwzględniona w `printenv boot_targets`. U-Boot
czyta z SD/eMMC tylko kernel, initramfs i DTB. Rootfs SATA jest montowany później
przez Linux jako `/dev/sda1`.

## Przygotowanie rootfs SATA

**Pomiń tę sekcję po instalacji z SD, USB lub PXE.** Poniższe polecenia służą
do ręcznego przygotowania SSD i mogą nadpisać zainstalowany system. Pobierz
`*-rootfs.ext4.xz` i `SHA256SUMS` z tego samego Release.

Wystarczy jedna partycja `/dev/sda1`. Jeśli już ją masz, przejdź do instrukcji
dla istniejącej partycji poniżej. Przykład z osobną partycją swap przewiduje
dużą partycję `/dev/sda1` i 2 GiB na `/dev/sda2`. Swap przydaje się przy 2 GB RAM, zwłaszcza
z Dockerem. Obraz ustawia `vm.swappiness=10`, więc system preferuje RAM i
ogranicza zbędne zapisy na SSD. Utwórz partycje na komputerze z Linuxem
(zastąp `/dev/sdX` dopiero po sprawdzeniu urządzenia):

```bash
disk=/dev/sdX
lsblk -d -o NAME,SIZE,MODEL,SERIAL,TRAN
lsblk -o NAME,SIZE,FSTYPE,LABEL,MOUNTPOINTS "$disk"

# Przerwij, jeśli którakolwiek partycja docelowa jest zamontowana.
if findmnt -rn -S "${disk}1" >/dev/null || \
   findmnt -rn -S "${disk}2" >/dev/null; then
  echo "docelowy SSD jest zamontowany; odmontuj go przed kontynuacją" >&2
  exit 1
fi

end_mib=$(( $(sudo blockdev --getsize64 "$disk") / 1024 / 1024 ))
swap_start_mib=$(( end_mib - 2048 ))
sudo parted --script "$disk" mklabel gpt
sudo parted --script "$disk" unit MiB \
  mkpart rootfs ext4 1 "$swap_start_mib" \
  mkpart swap linux-swap "$swap_start_mib" 100%
sudo partprobe "$disk"

grep 'rootfs\.ext4\.xz$' SHA256SUMS | sha256sum -c -
xzcat jetson-tk1-mainline-debian12-rootfs.ext4.xz | \
sudo dd of="${disk}1" bs=4M iflag=fullblock oflag=direct status=progress
sudo e2fsck -f "${disk}1"
sudo mkswap -L swap "${disk}2"
sync
```

Jeżeli SSD ma już odpowiednio dużą partycję `/dev/sda1` i opcjonalną
`/dev/sda2`, nie twórz ponownie tablicy partycji. W systemie ratunkowym Jetsona
umieść pobrane pliki na innym systemie plików i wykonaj:

```bash
grep 'rootfs\.ext4\.xz$' SHA256SUMS | sha256sum -c -
if findmnt -rn -S /dev/sda1 >/dev/null; then
  echo "/dev/sda1 jest zamontowane; zapis został przerwany" >&2
  exit 1
fi
xzcat jetson-tk1-mainline-debian12-rootfs.ext4.xz | \
  sudo dd of=/dev/sda1 bs=4M iflag=fullblock oflag=direct status=progress
sudo e2fsck -f /dev/sda1
# Tylko jeśli /dev/sda2 jest przeznaczona na nowy swap i można usunąć jej dane:
# sudo mkswap -L swap /dev/sda2
sync
```

`*-rootfs.ext4.xz` jest obrazem systemu plików, a nie całego dysku. Zawsze
zapisuj go na `/dev/sda1` (lub `${disk}1` na komputerze przygotowującym),
**nigdy na `/dev/sda` ani `${disk}`**. Po tym kroku PXE może pobrać pliki boot
przez TFTP, a Linux zamontuje przygotowany SSD jako główny system plików.

System plików root ma etykietę `rootfs`, ale kernel celowo wybiera `/dev/sda1`.
Wariant ręczny i PXE obsługują opcjonalną partycję z etykietą `swap`.
Instalator SD lub USB usuwa ten wpis z `fstab` i pozostawia jedną partycję na SSD.
Wygenerowany rootfs ma co najmniej 14 GiB. Podczas
pierwszego startu `tk1-grow-rootfs.service` rozszerza ext4 do pełnego rozmiaru
`/dev/sda1`; usługa nie zmienia tablicy partycji. Do obsługi SSD włączony jest
cotygodniowy `fstrim.timer`.

Po rozszerzeniu ext4 usługa `tk1-setup-swap.service` przy każdym starcie
sprawdza, czy swap jest aktywny. Jeśli `fstab` zawiera wpis `LABEL=swap`,
sprawdza także obecność urządzenia z tą etykietą.
Jeśli żaden z tych warunków nie zachodzi i dostępne jest co najmniej 6 GiB,
tworzy plik `/swapfile` o rozmiarze 4 GiB z uprawnieniami `0600`, aktywuje go
i dodaje wpis do `/etc/fstab`. Zachowuje istniejący plik i wpis. Jeśli brakuje
miejsca lub kernel nie obsługuje swapu, system uruchamia się bez tworzenia pliku.

## Przygotowanie nośnika boot

Dla dedykowanej karty SD zapisz kompletny obraz boot na całym urządzeniu:

```bash
xzcat jetson-tk1-mainline-debian12-boot-sd.img.xz | \
  sudo dd of=/dev/mmcblkX bs=4M iflag=fullblock oflag=direct status=progress
sync
```

Powstanie MBR i partycja ext2 512 MiB z etykietą `BOOT`. Dla istniejącego
układu SD/eMMC **nie nadpisuj całego urządzenia**. Zapisz `boot.ext2.xz` na
odpowiedniej partycji boot albo rozpakuj `boot-files.tar.xz`:

```bash
sudo mount /dev/mmcblkXp1 /mnt/boot
sudo tar -xJf jetson-tk1-mainline-debian12-boot-files.tar.xz -C /mnt/boot
sync
sudo umount /mnt/boot
```

Dokładnie sprawdź ścieżki urządzeń. `dd` uruchomione dla błędnego SSD, SD lub
eMMC zniszczy znajdujące się tam dane.

## Bootowanie sieciowe PXE/TFTP + instalacja rootfs

Pakiet opublikowany jako GitHub Release udostępnia trzy pozycje menu PXE:

- **Boot Debian 12 from existing SATA `/dev/sda1`** — zwykły i domyślny start;
- **INSTALL rootfs from GitHub HTTPS (DESTRUCTIVE)** — pobiera obraz bezpośrednio
  z tego samego GitHub Release;
- **INSTALL rootfs from local HTTP (DESTRUCTIVE)** — pobiera obraz z lokalnego
  serwera `${serverip}:8080`.

Kernel, initramfs, DTB i menu są pobierane przez TFTP. Duży
`rootfs.ext4.xz` może być pobrany alternatywnie przez HTTPS z GitHuba albo HTTP
z serwera lokalnego. W obu przypadkach jest przesyłany strumieniowo do
`xz | dd`, z obsługą błędów, ponawiania i SHA-256. TFTP nadal obsługuje cały
etap startowy. Build bez publikacji Release zawiera tylko wariant lokalny,
ponieważ zasób GitHub jeszcze nie istnieje.

Poniższy przykład zakłada wydzieloną sieć instalacyjną, adres serwera
`192.168.50.1` i interfejs `enp3s0`. Zmień je zgodnie ze swoim serwerem. Nie
uruchamiaj drugiego serwera DHCP w zwykłej sieci domowej.

### Krok 1: przygotuj pliki

Zawsze pobierz archiwum PXE i `SHA256SUMS` z tego samego Release, sprawdź
archiwum i rozpakuj je:

```bash
grep -- '-pxe\.tar\.xz$' SHA256SUMS | sha256sum -c -
sudo install -d -m 0755 /srv/tftp
sudo tar -xJf jetson-tk1-mainline-debian12-pxe.tar.xz -C /srv/tftp
find /srv/tftp -maxdepth 3 -type f -print
```

Tylko dla lokalnego HTTP pobierz również rootfs, sprawdź go i skopiuj:

```bash
grep -- '-rootfs\.ext4\.xz$' SHA256SUMS | sha256sum -c -
sudo install -m 0644 jetson-tk1-mainline-debian12-rootfs.ext4.xz /srv/tftp/
```

Użyj nazw `nvidia` zamiast `mainline`, jeżeli instalujesz wariant NVIDIA.
Powstanie wspólny katalog udostępniany przez TFTP i HTTP:

```text
/srv/tftp/
├── pxelinux.cfg/default
├── README-PXE.txt
├── pxe
├── jetson-tk1-mainline-debian12-rootfs.ext4.xz  # tylko lokalny HTTP
└── jetson-tk1-mainline-debian12/
    ├── zImage
    ├── initrd.img
    ├── tegra124-jetson-tk1.dtb
    ├── manifest.txt
    └── rootfs.sha256
```

### Krok 2: uruchom DHCP i TFTP

Jetson musi mieć U-Boot z Ethernetem, DHCP, TFTP oraz poleceniem `pxe`.
Najprostszy serwer dla wydzielonego interfejsu zapewnia `dnsmasq`:

```bash
sudo apt-get install dnsmasq python3
sudo ip address add 192.168.50.1/24 dev enp3s0
sudo ip link set enp3s0 up
```

Utwórz `/etc/dnsmasq.d/jetson-tk1-pxe.conf`:

```ini
interface=enp3s0
bind-interfaces
dhcp-range=192.168.50.20,192.168.50.50,255.255.255.0,1h
dhcp-option=3
enable-tftp
tftp-root=/srv/tftp
dhcp-boot=pxe
log-dhcp
```

Pusta opcja `dhcp-option=3` nie ogłasza bramy w izolowanej sieci, dlatego ten
wariant nadaje się do instalacji z lokalnego HTTP. Pobieranie z GitHuba wymaga
DHCP przekazującego działającą bramę i DNS oraz dostępu do Internetu. Jeżeli masz
już DHCP, zamiast uruchamiać drugi ustaw w nim adres `next-server`/option 66 na
adres TFTP i nazwę pliku startowego/option 67 na `pxe`.

```bash
sudo dnsmasq --test
sudo systemctl restart dnsmasq
sudo journalctl -u dnsmasq -f
```

### Krok 3: wybierz źródło obrazu

**GitHub HTTPS:** nie uruchamiaj lokalnego HTTP. Upewnij się, że Release jest
publiczny, a Jetson otrzymuje z DHCP bramę i DNS oraz może łączyć się z
`github.com`. W menu wybierzesz **INSTALL rootfs from GitHub HTTPS**. Adres
konkretnego tagu i pliku jest automatycznie osadzany w artefakcie PXE przez
GitHub Actions. Zegar RTC Jetsona musi wskazywać poprawną datę, inaczej
weryfikacja certyfikatu HTTPS zostanie zatrzymana; w takim przypadku popraw
czas albo wybierz lokalny HTTP.

**Lokalny HTTP:** działa również bez Internetu. Zalecany serwer jest zdefiniowany
w `docker/pxe-http/Dockerfile`, a `compose.pxe-http.yml` montuje `/srv/tftp`
tylko do odczytu. Z katalogu głównego repozytorium wykonaj:

```text
host: ${PXE_FILES_DIR:-/srv/tftp}  ->  kontener: /srv/files (read-only)
```

Nie używamy instrukcji Dockerfile `ADD` ani `COPY` dla artefaktów. Skopiowałaby
ona wielogigabajtowy rootfs do warstwy obrazu i wymagałaby ponownego builda po
każdej zmianie pliku. Bind mount udostępnia aktualną zawartość katalogu hosta.

```bash
PXE_FILES_DIR=/srv/tftp PXE_HTTP_BIND=192.168.50.1 \
  docker compose -f compose.pxe-http.yml up --build -d
docker compose -f compose.pxe-http.yml ps
curl --fail http://192.168.50.1:8080/healthz
curl --fail --head \
  http://192.168.50.1:8080/jetson-tk1-mainline-debian12-rootfs.ext4.xz
```

W menu wybierz **INSTALL rootfs from local HTTP**. Ten prosty serwer nie
zapewnia uwierzytelniania ani szyfrowania; używaj go tylko w zaufanej,
wydzielonej sieci i zatrzymaj po instalacji. Port TCP 8080 musi być
dostępny z Jetsona. Logi i zatrzymanie kontenera:

```bash
docker compose -f compose.pxe-http.yml logs -f pxe-http
docker compose -f compose.pxe-http.yml down
```

Bez Compose można zbudować i uruchomić ten sam Dockerfile bezpośrednio:

```bash
docker build -t jetson-tk1-pxe-http:local docker/pxe-http
docker run --rm --name jetson-tk1-pxe-http \
  --read-only --tmpfs /tmp:size=16m,mode=1777 \
  --cap-drop ALL --security-opt no-new-privileges \
  -p 192.168.50.1:8080:8080 \
  -v /srv/tftp:/srv/files:ro \
  jetson-tk1-pxe-http:local
```

Awaryjnie, bez Dockera, nadal można użyć
`cd /srv/tftp && python3 -m http.server 8080 --bind 192.168.50.1`.

### Krok 4: otwórz menu PXE przez konsolę szeregową

Podłącz konsolę 115200 8N1, zatrzymaj automatyczny start U-Boot i wykonaj:

```text
=> help pxe
=> printenv pxefile_addr_r kernel_addr_r ramdisk_addr_r fdt_addr_r
=> setenv autoload no
=> dhcp
=> setenv bootfile pxe
=> pxe get
=> pxe boot
```

Po wyświetleniu menu wybierz strzałkami instalację z **GitHub HTTPS** albo
**local HTTP**. Obie pozycje zapisują `/dev/sda1`. Timeout uruchamia zwykły
boot, a nie instalator.
Jeśli brakuje `help pxe` albo którejś zmiennej adresowej, zaktualizuj U-Boot.
Niektóre wersje distro-boot pozwalają też użyć `run bootcmd_pxe`. Szczegóły:
[dokumentacja formatu i poleceń PXE U-Boot](https://docs.u-boot.org/en/stable/usage/pxe.html).

### Krok 5: potwierdź zapis SSD

Instalator kolejno:

1. pobiera obraz bez zapisywania i porównuje jego SHA-256 z sumą osadzoną w
   menu PXE;
2. pokazuje wykryty `/dev/sda` i pozwala zachować istniejącą tablicę partycji
   albo — po wpisaniu `ERASE-SDA` — utworzyć GPT z rootfs i swap 2 GiB;
3. sprawdza, czy `/dev/sda1` istnieje, nie jest zamontowane i mieści obraz;
4. wymaga wpisania `WRITE-SDA1`, ponownie pobiera obraz i strumieniowo zapisuje
   go na partycji, jednocześnie ponownie sprawdzając SHA-256 transferu;
5. wykonuje `e2fsck`, inicjuje `/dev/sda2` jako swap tylko przy tworzeniu nowej GPT i proponuje
   restart.

Przerwanie zasilania lub sieci podczas zapisu pozostawi niekompletny rootfs.
W takim przypadku uruchom instalator ponownie. Tryb `ERASE-SDA` usuwa całą
zawartość `/dev/sda`; zwykły tryb nadpisuje całą zawartość `/dev/sda1`.

### Krok 6: uruchom zainstalowany system

Po restarcie ponownie wykonaj `pxe get` i `pxe boot` albo skonfiguruj
`boot_targets`. Pozostaw domyślną pozycję **Boot Debian 12 from existing SATA
`/dev/sda1`**. TFTP dostarczy kernel, initramfs i DTB, a Linux zamontuje nowy
rootfs z SSD. HTTP nie jest już potrzebny do zwykłego startu.

Początkowe konto konsoli to `debian`, hasło `debian`. Przy pierwszym logowaniu
przez konsolę szeregową wymagana jest zmiana hasła. Klucze hosta SSH są
generowane podczas pierwszego uruchomienia. Zmień dane logowania przed
podłączeniem urządzenia do niezaufanej sieci.

## Testy na urządzeniu

Po pierwszym starcie sprawdź podstawowe usługi:

```bash
systemctl --failed
ip address
swapon --show
cat /proc/sys/vm/swappiness
findmnt /
systemctl status tk1-grow-rootfs.service
journalctl -b -u tk1-setup-swap.service
# Tylko Mainline
sudo docker run --rm hello-world
```

Dla NVIDIA sprawdź XFCE poleceniem `startx` w lokalnej konsoli HDMI.
Sprawdź też `nvcc --version` i przykład CUDA niezależnie od pulpitu.
NVIDIA nie udostępniła obsługiwanej implementacji GPU OpenCL dla Jetson TK1;
sam loader ICD jej nie zapewni. Dla mainline sprawdź błędy firmware Nouveau w
`dmesg` i uruchom `glxinfo -B`. Mainline wymaga firmware z komponentu Debiana
`non-free-firmware`.

## Struktura repozytorium i walidacja

Fabryki znajdują się w `.github/workflows/`. Wspólna logika rootfs, NVIDIA i
budowy obrazów jest w `scripts/`, a fragment konfiguracji kernela Docker/Nouveau
w `scripts/config/`.

Przed wysłaniem zmian uruchom:

```bash
actionlint .github/workflows/*.yml
shellcheck scripts/*.sh
git diff --check
```

Pełna budowa wymaga Linuxa, uprawnień root, emulacji QEMU, montowania loop,
dostępu do sieci i kilku gigabajtów miejsca. Wspieranym środowiskiem budowy jest
GitHub Actions.

## Bezpieczeństwo i status wsparcia

Wariant NVIDIA celowo łączy przestarzały kernel, archiwalne CUDA i nowoczesny
userspace. Nie otrzymuje aktualnych poprawek bezpieczeństwa kernela, a
repozytorium CUDA nie ma współczesnego łańcucha zaufania. Nie używaj go jako
systemu produkcyjnego wystawionego do Internetu. Przed publiczną dystrybucją
artefaktów Release sprawdź licencje NVIDIA L4T/CUDA.
