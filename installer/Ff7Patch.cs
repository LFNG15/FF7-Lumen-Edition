// Aplicador do patch da traducao PT-BR de FINAL FANTASY VII (Steam).
// Compilado pelo instalar.ps1 com Add-Type (C# 5 / .NET Framework 4).
using System;
using System.Collections.Generic;
using System.IO;
using System.IO.Compression;
using System.Security.Cryptography;
using System.Text;

public static class Ff7Patch
{
    public class FilePatch
    {
        public string Rel, SrcSha, DstSha;
        public byte Kind;
        public byte[] Delta;
        public List<Entry> Entries = new List<Entry>();
    }

    public class Entry
    {
        public string Name;
        public byte Lz;
        public byte[] Delta;
    }

    // ---------- leitura do patch ----------
    public static List<FilePatch> Load(string path)
    {
        byte[] raw;
        using (var fs = File.OpenRead(path))
        using (var gz = new GZipStream(fs, CompressionMode.Decompress))
        using (var ms = new MemoryStream())
        {
            gz.CopyTo(ms);
            raw = ms.ToArray();
        }
        var r = new BinaryReader(new MemoryStream(raw));
        var magic = Encoding.ASCII.GetString(r.ReadBytes(8));
        if (magic != "FF7PTBR\x01") throw new Exception("Arquivo de patch invalido.");
        var list = new List<FilePatch>();
        uint n = r.ReadUInt32();
        for (uint i = 0; i < n; i++)
        {
            var f = new FilePatch();
            f.Rel = Str(r); f.SrcSha = Str(r); f.DstSha = Str(r);
            f.Kind = r.ReadByte();
            if (f.Kind == 0)
            {
                f.Delta = r.ReadBytes((int)r.ReadUInt32());
            }
            else
            {
                uint ne = r.ReadUInt32();
                for (uint k = 0; k < ne; k++)
                {
                    var e = new Entry();
                    e.Name = Str(r); e.Lz = r.ReadByte();
                    e.Delta = r.ReadBytes((int)r.ReadUInt32());
                    f.Entries.Add(e);
                }
            }
            list.Add(f);
        }
        return list;
    }

    static string Str(BinaryReader r)
    {
        int len = r.ReadUInt16();
        return Encoding.UTF8.GetString(r.ReadBytes(len));
    }

    public static string Sha1(byte[] d)
    {
        using (var h = SHA1.Create())
        {
            var sb = new StringBuilder();
            foreach (var b in h.ComputeHash(d)) sb.Append(b.ToString("x2"));
            return sb.ToString();
        }
    }

    // ---------- delta ----------
    static long VarInt(byte[] d, ref int p)
    {
        long v = 0; int shift = 0;
        while (true)
        {
            byte b = d[p++];
            v |= (long)(b & 0x7F) << shift;
            if ((b & 0x80) == 0) return v;
            shift += 7;
        }
    }

    public static byte[] ApplyDelta(byte[] src, byte[] delta)
    {
        var o = new MemoryStream();
        int p = 0;
        while (true)
        {
            byte op = delta[p++];
            if (op == 0) break;
            if (op == 1)
            {
                int off = (int)VarInt(delta, ref p);
                int len = (int)VarInt(delta, ref p);
                o.Write(src, off, len);
            }
            else if (op == 2)
            {
                int len = (int)VarInt(delta, ref p);
                o.Write(delta, p, len);
                p += len;
            }
            else throw new Exception("Patch corrompido.");
        }
        return o.ToArray();
    }

    // ---------- LZSS (FF7) ----------
    public static byte[] LzssDecompress(byte[] d)
    {
        int clen = BitConverter.ToInt32(d, 0);
        int n = Math.Min(clen, d.Length - 4);
        var o = new List<byte>(clen * 2);
        int i = 0;
        while (i < n)
        {
            int ctrl = d[4 + i]; i++;
            for (int b = 0; b < 8; b++)
            {
                if (i >= n) break;
                if ((ctrl & (1 << b)) != 0)
                {
                    o.Add(d[4 + i]); i++;
                }
                else
                {
                    if (i + 1 >= n) { i = n; break; }
                    int b1 = d[4 + i], b2 = d[4 + i + 1]; i += 2;
                    int ln = (b2 & 0x0F) + 3;
                    int tail = o.Count;
                    int real = tail - ((tail - 18 - (b1 | ((b2 & 0xF0) << 4))) & 0xFFF);
                    for (int k = 0; k < ln; k++)
                    {
                        int q = real + k;
                        o.Add(q >= 0 ? o[q] : (byte)0);
                    }
                }
            }
        }
        return o.ToArray();
    }

    // Mesmo resultado do lzss_compress_fast do build: para cada posicao,
    // o maior casamento na janela e, entre os de mesmo tamanho, o mais recente.
    public static byte[] LzssCompress(byte[] data)
    {
        int n = data.Length;
        var o = new List<byte>(n + n / 8 + 16);
        var head = new int[1 << 16];
        for (int k = 0; k < head.Length; k++) head[k] = -1;
        var prev = new int[Math.Max(n, 1)];
        int inserted = 0;
        int i = 0, ctrlPos = 0, bit = 8;
        while (i < n)
        {
            if (bit == 8) { ctrlPos = o.Count; o.Add(0); bit = 0; }
            int lo = i > 4078 ? i - 4078 : 0;
            int best = 0, bp = 0;
            // insere posicoes ate i-1 (precisam de 3 bytes)
            while (inserted < i)
            {
                if (inserted + 3 <= n)
                {
                    int h = Key(data, inserted);
                    prev[inserted] = head[h];
                    head[h] = inserted;
                }
                inserted++;
            }
            if (i + 3 <= n && i > 0)
            {
                int maxl = Math.Min(18, n - i);
                int h = Key(data, i);
                for (int p = head[h]; p >= lo; p = prev[p])
                {
                    if (data[p] != data[i] || data[p + 1] != data[i + 1] || data[p + 2] != data[i + 2]) continue;
                    int l = 3;
                    while (l < maxl && data[p + l] == data[i + l]) l++;
                    if (l > best) { best = l; bp = p; if (l == maxl) break; }
                }
            }
            if (best >= 3)
            {
                int off = (bp - 18) & 0xFFF;
                o.Add((byte)(off & 0xFF));
                o.Add((byte)(((off >> 4) & 0xF0) | (best - 3)));
                i += best;
            }
            else
            {
                o[ctrlPos] = (byte)(o[ctrlPos] | (1 << bit));
                o.Add(data[i]); i++;
            }
            bit++;
        }
        var res = new byte[4 + o.Count];
        BitConverter.GetBytes(o.Count).CopyTo(res, 0);
        o.CopyTo(res, 4);
        return res;
    }

    static int Key(byte[] d, int p)
    {
        return ((d[p] << 8) ^ (d[p + 1] << 4) ^ d[p + 2]) & 0xFFFF;
    }

    // ---------- LGP ----------
    public static byte[] ApplyLgp(byte[] d, List<Entry> entries)
    {
        int n = BitConverter.ToInt32(d, 12);
        var names = new string[n];
        var offs = new int[n];
        var lens = new int[n];
        for (int i = 0; i < n; i++)
        {
            int o = 16 + 27 * i;
            int z = 0;
            while (z < 20 && d[o + z] != 0) z++;
            names[i] = Encoding.GetEncoding(28591).GetString(d, o, z);
            offs[i] = BitConverter.ToInt32(d, o + 20);
            lens[i] = BitConverter.ToInt32(d, offs[i] + 20);
        }
        var repl = new Dictionary<string, byte[]>();
        foreach (var e in entries)
        {
            int idx = Array.IndexOf(names, e.Name);
            if (idx < 0) throw new Exception("Entrada nao encontrada: " + e.Name);
            var cur = new byte[lens[idx]];
            Buffer.BlockCopy(d, offs[idx] + 24, cur, 0, cur.Length);
            if (e.Lz == 1)
                repl[e.Name] = LzssCompress(ApplyDelta(LzssDecompress(cur), e.Delta));
            else
                repl[e.Name] = ApplyDelta(cur, e.Delta);
        }
        int first = int.MaxValue, last = 0;
        for (int i = 0; i < n; i++)
        {
            first = Math.Min(first, offs[i]);
            last = Math.Max(last, offs[i] + 24 + lens[i]);
        }
        var head = new byte[first];
        Buffer.BlockCopy(d, 0, head, 0, first);
        var order = new int[n];
        for (int i = 0; i < n; i++) order[i] = i;
        Array.Sort(order, (a, b) => offs[a].CompareTo(offs[b]));
        var body = new MemoryStream();
        foreach (int i in order)
        {
            byte[] data;
            if (!repl.TryGetValue(names[i], out data))
            {
                data = new byte[lens[i]];
                Buffer.BlockCopy(d, offs[i] + 24, data, 0, data.Length);
            }
            BitConverter.GetBytes(first + (int)body.Length).CopyTo(head, 16 + 27 * i + 20);
            body.Write(d, offs[i], 20);
            body.Write(BitConverter.GetBytes(data.Length), 0, 4);
            body.Write(data, 0, data.Length);
        }
        var res = new MemoryStream();
        res.Write(head, 0, head.Length);
        body.WriteTo(res);
        res.Write(d, last, d.Length - last);
        return res.ToArray();
    }

    public static byte[] Apply(FilePatch f, byte[] src)
    {
        return f.Kind == 0 ? ApplyDelta(src, f.Delta) : ApplyLgp(src, f.Entries);
    }
}
