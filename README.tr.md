# Galaxy S9 (BCM4361) dahili Wi-Fi monitör modu

Samsung Galaxy S9'un (SM-G960F / starlte) **dahili** Broadcom BCM4361 Wi-Fi'ında radiotap
başlıklı, pasif 802.11 monitör modu. Harici adaptör ya da firmware yamasına gerek yok.

[English README](README.md)

Telefonun vendor bölümünde Broadcom'un monitör firmware'i (`bcmdhd_mon.bin`,
"13.50.3 B2 Monitor") zaten var, ancak stock bcmdhd sürücüsü onu kullanamıyor. Bu proje
sürücüyü yamalayıp yüklenebilir bir modül (`dhdmon.ko`) olarak derliyor. Modül bu
firmware'i çalıştırıyor ve standart bir `mon0` monitör arayüzü sunuyor.

| Özellik | Durum |
|---|---|
| Radiotap'lı monitör modu (`tcpdump`, Wireshark pcap) | ✅ |
| 2.4 GHz, 5 GHz, DFS kanalları | ✅ (1, 6, 11, 36, 52, 100, 149 doğrulandı) |
| `iw dev mon0 set channel N`, kanal gezme (Kismet, airodump-ng) | ✅ |
| Yeniden başlatmadan normal Wi-Fi'a dönüş | ✅ |
| Yük altında kararlılık | ✅ (kanal 6 ve 36'da 10'ar dk, saniyede ~1700 kareye kadar) |
| Paket enjeksiyonu | ❌ desteklenmiyor, kapsam dışı |

## Gereksinimler

- **Resmi LineageOS 20** ve onun kendi kernel'i **`4.9.118-g6a9461f9460c`** çalıştıran Galaxy
  S9 **SM-G960F (Exynos)**. Kontrol etmek için: `adb shell uname -r`.
  - Hazır modül yalnızca tam olarak bu kernel derlemesinde yüklenir. Farklı bir kernel
    kullanıyorsanız modülü kendi kernel kaynağınız ve commit'inizle derleyin (aşağıda).
- Root (Magisk). SELinux permissive ile test edildi.
- Android tarafında `iw` ve `tcpdump`. Kali NetHunter (uygulama + chroot) kurulumu bunları
  sağlar; NetHunter kernel'i gerekmez.
- Telefonda `/vendor/firmware/bcmdhd_mon.bin_b2` dosyasının bulunması.

## Hızlı başlangıç

[Releases](../../releases) sayfasından `dhdmon.ko`'yu indirin, sonra bilgisayardan:

```sh
adb push dhdmon.ko /data/local/tmp/dhdmon.ko
adb push scripts/monmode.sh /sdcard/monmode.sh
adb shell "su -c 'sh /sdcard/monmode.sh 6'"
```

Telefonda bir root kabuğunda çalıştırın (`adb shell` + `su`, Termux + `su` ya da
NetHunter'ın *AndroidSu* terminali):

```sh
sh /sdcard/monmode.sh 6        # kanal 6'da monitörü aç (ya da 36, 149, ...)
sh /sdcard/monmode.sh listen   # çevredeki ağları listele, Ctrl+C ile dur
sh /sdcard/monmode.sh all      # bütün kareleri göster
sh /sdcard/monmode.sh status   # firmware / arayüz / kanal durumu
sh /sdcard/monmode.sh off      # mon0'ı kaldır
sh /sdcard/monmode.sh stock    # modülü kaldır, normal Wi-Fi'a dön
```

Wireshark için kayıt almak:

```sh
tcpdump -Z root -i mon0 -w /sdcard/capture.pcap     # Ctrl+C, sonra: adb pull /sdcard/capture.pcap
```

Monitör açıkken normal Wi-Fi kapalı olur, internet için mobil veri kullanın. `stock`
komutu normal Wi-Fi'ı geri getirir.

**Kismet:** Monitörü Android root kabuğunda açın, ardından NetHunter Kali terminalinde
`kismet -c mon0` çalıştırın. Telefonun tarayıcısında `http://localhost:2501` adresini
açın.

**Kararlılık testi:** `sh /sdcard/montest.sh 10 6 36` komutu kanal 6 ve 36'da 10'ar
dakika dinler.

## Kaynaktan derleme

Linux'ta (Ubuntu 24.04, GCC 13.3 ile test edildi):

```sh
sudo apt install git make gcc bc bison flex libssl-dev gcc-aarch64-linux-gnu
./build.sh
```

`build.sh` şunları yapar:

1. [LineageOS/android_kernel_samsung_exynos9810](https://github.com/LineageOS/android_kernel_samsung_exynos9810) reposunu klonlar ve
   `6a9461f9460c` commit'ine (`lineage-20` dalının ucu) geçer.
2. Yamayı uygular.
3. Kernel sürüm dizesini telefondakiyle eşleştirir.
4. `exynos9810-starlte_defconfig` + `CONFIG_BCM4361=m` yapılandırmasıyla modülü derler.

Ortaya çıkan `vermagic` değeri telefondaki `uname -r` çıktısıyla aynı olmalıdır. Başka
bir kernel'e taşımak için `build.sh` içindeki `KERNEL_REPO`, `KERNEL_COMMIT` ve
`DEFCONFIG` değerlerini değiştirin.

Çözülen sorunların kök nedenleri [docs/TECHNICAL_NOTES.md](docs/TECHNICAL_NOTES.md)
dosyasında (İngilizce) anlatılıyor.

## Sorumlu kullanım

Bu araç sadece dinler. Yalnızca size ait ya da test etmeye yetkili olduğunuz ağları
izleyin. Başkalarının trafiğini kaydetmek bulunduğunuz ülkede yasa dışı olabilir.

## Lisans

Yama ve script'ler, değiştirdikleri sürücü gibi **GPL-2.0** lisanslıdır
([LICENSE](LICENSE)). Firmware repoya dahil değildir. Firmware Broadcom'a ve Samsung'a
aittir ve zaten cihazda bulunur.
