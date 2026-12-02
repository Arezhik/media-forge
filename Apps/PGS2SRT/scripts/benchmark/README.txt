PGS2SRT Metal GPU benchmark

Unzip this folder.

The pgs2srt binary is unsigned. Clear quarantine, then run the benchmark:

xattr -dr com.apple.quarantine .

./run-benchmark.sh /path/to/file.sup

Send back results.txt from the directory where you ran the script.

To make a .sup from an MKV, list the tracks and extract the PGS subtitle track. N is that track number:

mkvmerge -i file.mkv
mkvextract file.mkv tracks N:file.sup
