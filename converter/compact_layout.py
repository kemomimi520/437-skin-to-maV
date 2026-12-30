"""Read the five shared columns of legacy label metrics in a portable build."""
import hashlib
import lzma
import struct


class CompactLayout:
    def __init__(self, path, expected):
        data = lzma.decompress(path.read_bytes())
        if hashlib.sha256(data).hexdigest() != expected:
            raise ValueError('字体布局数据损坏')
        size_count, count = struct.unpack_from('<HH', data)
        self.sizes = struct.unpack_from(f'<{size_count}H', data, 4)
        offset = 4 + 2 * size_count
        flags = data[offset:offset + 8192]
        self.codes = [c for c in range(32, 65536) if flags[c >> 3] & (1 << (c & 7))]
        offset += len(flags)
        self.stride = (size_count + 15) // 16
        self.columns = []
        for _ in range(5):
            rows, = struct.unpack_from('<H', data, offset)
            offset += 2
            ids = struct.unpack_from(f'<{count}H', data, offset)
            offset += 2 * count
            num_runs, = struct.unpack_from('<H', data, offset)
            offset += 2
            runs = memoryview(data)[offset:offset + 16 * num_runs].cast('b')
            offset += len(runs)
            sums = [sum(runs[i:i + 16]) for i in range(0, len(runs), 16)]
            end = offset + 2 * rows * self.stride
            # All supported Windows targets are little-endian.
            chunks = memoryview(data)[offset:end].cast('H')
            offset = end
            self.columns.append((ids, runs, sums, chunks))
        if len(self.codes) != count or offset != len(data):
            raise ValueError('字体布局数据不完整')

    def fill(self, index, record, size, origin):
        """Restore every non-bitmap character using exact FreeType pixel edges."""
        if size not in self.sizes:
            raise ValueError('字号超出范围')
        whole, rest = divmod(self.sizes.index(size), 16)
        columns = []
        for ids, runs, sums, chunks in self.columns:
            values = []
            for start in range(0, len(chunks), self.stride):
                end = start + whole
                at = 16 * chunks[end]
                total = sum(sums[i] for i in chunks[start:end])
                values.append(total + sum(runs[at:at + rest + 1]))
            columns.append(map(values.__getitem__, ids))
        for code, x, y, right, bottom, advance in zip(self.codes, *columns):
            width, height = right - x, y - bottom
            if width and height:
                record.pack_into(index, code * record.size, 0, 0, 0, 0,
                                 width + 2, height, x + 1, origin - y - 1, advance, x, y)
            else:
                record.pack_into(index, code * record.size, 0, 0, 0, 0,
                                 0, 0, 0, 0, advance, 0, 0)
        return len(self.codes)
