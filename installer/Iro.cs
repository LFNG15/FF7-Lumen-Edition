// Leitor do formato .iro do 7th Heaven (versao 1.x, arquivos sem compressao), usado para instalar
// o NiNoStyle a partir dos pacotes do catalogo do 7th Heaven no modo 'direct' do FFNx.
// Cabecalho: "IROS", versao, flags, offset do diretorio, numero de arquivos. No diretorio: um int
// com o numero de entradas e, para cada uma: ushort tamanho da entrada, ushort tamanho do nome,
// nome em UTF-16, int flags (0 = sem compressao), long offset, int tamanho.
using System;
using System.Collections.Generic;
using System.IO;
using System.Text;

public class IroItem {
    public string Rel;      // caminho de destino relativo a pasta escolhida, ex.: char\aaaa.hrc
    public long Offset;
    public int Length;
    public int Pasta;       // indice da pasta (na ordem do mod.xml) de onde veio
}

public static class Iro {
    // Seleciona os arquivos das pastas pedidas. Como no 7th Heaven (Wrap.MapFile), quando duas
    // pastas trazem o mesmo arquivo vale a que vem primeiro na lista.
    public static List<IroItem> Select(string path, string[] pastas) {
        string[] pre = new string[pastas.Length];
        for (int k = 0; k < pastas.Length; k++)
            pre[k] = pastas[k].Replace('/', '\\').TrimEnd('\\').ToLowerInvariant() + "\\";
        var best = new Dictionary<string, IroItem>(StringComparer.OrdinalIgnoreCase);
        var order = new List<string>();
        using (var fs = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read, 1 << 16))
        using (var br = new BinaryReader(fs)) {
            if (Encoding.ASCII.GetString(br.ReadBytes(4)) != "IROS") throw new InvalidDataException("nao e um arquivo .iro: " + path);
            br.ReadInt32(); br.ReadInt32();
            int dir = br.ReadInt32();
            fs.Position = dir;
            int n = br.ReadInt32();
            for (int i = 0; i < n; i++) {
                int el = br.ReadUInt16(), fl = br.ReadUInt16();
                string name = Encoding.Unicode.GetString(br.ReadBytes(fl));
                int flags = br.ReadInt32();
                long off = br.ReadInt64();
                int len = br.ReadInt32();
                int resto = el - 4 - fl - 16;
                if (resto > 0) br.ReadBytes(resto);
                string low = name.ToLowerInvariant();
                for (int k = 0; k < pre.Length; k++) {
                    if (!low.StartsWith(pre[k], StringComparison.Ordinal)) continue;
                    if (flags != 0) throw new NotSupportedException("arquivo comprimido no .iro: " + name);
                    string rel = low.Substring(pre[k].Length);
                    IroItem cur;
                    if (!best.TryGetValue(rel, out cur)) { order.Add(rel); best[rel] = new IroItem { Rel = rel, Offset = off, Length = len, Pasta = k }; }
                    else if (k < cur.Pasta) { cur.Offset = off; cur.Length = len; cur.Pasta = k; }
                }
            }
        }
        var res = new List<IroItem>(order.Count);
        foreach (string r in order) res.Add(best[r]);
        return res;
    }

    public static void Copy(FileStream src, IroItem it, string dst) {
        src.Position = it.Offset;
        byte[] buf = new byte[1 << 16];
        using (var o = new FileStream(dst, FileMode.Create, FileAccess.Write, FileShare.None, 1 << 16)) {
            int left = it.Length;
            while (left > 0) {
                int r = src.Read(buf, 0, Math.Min(buf.Length, left));
                if (r <= 0) throw new EndOfStreamException("arquivo .iro truncado");
                o.Write(buf, 0, r);
                left -= r;
            }
        }
    }
}
