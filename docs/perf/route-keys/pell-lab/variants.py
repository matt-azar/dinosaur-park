b=open('base.zig').read()
a=b.index('            var kid = first;')
z=b.index('            if (h[kid]',a)
t=b[:a]+'''            var kid = first;
            if (first + 3 < len) {
                const left = first + @as(usize, @intFromBool(h[first+1] < h[first]));
                const right = first + 2 + @as(usize, @intFromBool(h[first+3] < h[first+2]));
                kid = if (h[left] <= h[right]) left else right;
            } else {
                var k = first + 1;
                while (k < len) : (k += 1) {
                    if (h[k] < h[kid]) kid = k;
                }
            }
'''+b[z:]
def cache(src):
    a=src.index('        const steps = switch (kind)')
    z=src.index('        if (steps == 0)',a)
    return src[:a]+'''        const steps = m.masks[@intFromEnum(kind)][i];
'''+src[z:]
for name,src in [('tour',t),('mask',cache(b)),('both',cache(t))]:
    open(name+'.zig','w').write(src)
dirs=[(1,0),(-1,0),(0,1),(0,-1),(1,1),(-1,1),(1,-1),(-1,-1)]
mask=[sum(1<<i for i,(x,y) in enumerate(dirs) if x*u+y*v>=0) for u,v in dirs]
print(mask)
for name,src in [('prune',b),('all',cache(t))]:
    pos=src.index('        const steps = ',src.index('pub fn find'))
    src=src[:pos]+src[pos:].replace('        const steps = ','        const legal = ',1).replace('        if (steps == 0)', '''        const forward = [_]u8{ '''+', '.join(map(str,mask))+''' };
        const steps = if (i == start) legal else legal & forward[nodes[i].via & 7];
        if (steps == 0)''',1)
    open(name+'.zig','w').write(src)
