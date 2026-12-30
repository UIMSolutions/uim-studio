"""Runs inside of gdb and adds commands to its machine interface.

-studio-variables      variables of the selected frame
-studio-watch PATH...  values of paths like `order.items[0].name` or `stock["x"]`

Values are only read from memory. Functions of the program are never called, because they
could change it or not return. The layouts of D are those of 64-bit programs.
"""
import json
import re
import struct

import gdb

MAX_DEPTH = 3
MAX_ITEMS = 50
MAX_TEXT = 500
MAX_JSON = 4000
PATH = re.compile(r'\.?([A-Za-z_]\w*)|\[(\d+)\]|\["([^"\\]*)"\]')


class Unavailable(Exception):
    pass


class Budget:
    """Keeps answers small, also for large or damaged data."""

    def __init__(self):
        self.values = 2000
        self.characters = 100_000

    def take(self, text=''):
        self.values -= 1
        self.characters -= len(text)
        if self.values < 0 or self.characters < 0:
            raise Unavailable('… (zu viele Werte)')


def plain(kind):
    return kind.strip_typedefs().unqualified()


def name_of(kind):
    """Name without const, immutable and so on."""
    name = str(kind.unqualified())
    while True:
        match = re.fullmatch(r'(?:const|immutable|shared|inout)\((.*)\)', name) or re.fullmatch(r'(?:const|volatile) (.*)', name)
        if not match:
            return name
        name = match[1]


def full_type(kind):
    """DMD often refers to declarations without fields. The full type has the same name."""
    kind = plain(kind)
    if is_struct(kind) and not kind.fields():
        try:
            return plain(gdb.lookup_type(name_of(kind)))
        except gdb.error:
            pass
    return kind


def complete(value):
    """The value with its full type."""
    kind = plain(value.type)
    if is_struct(kind) and not kind.fields() and value.address is not None:
        return value.address.cast(full_type(kind).pointer()).dereference()
    return value


def is_struct(kind):
    return kind.code in (gdb.TYPE_CODE_STRUCT, gdb.TYPE_CODE_UNION)


def members(value):
    """Pairs of name and value. Fields of base classes and anonymous unions are included."""
    value = complete(value)
    for field in value.type.strip_typedefs().fields():
        if not hasattr(field, 'bitpos'):
            continue  # static
        if field.is_base_class:
            if field.name != 'object.Object':
                yield from members(value[field])
        elif not field.name:
            yield from members(value[field])
        elif not field.name.startswith('__'):
            yield field.name, value[field]


def member(value, name):
    for key, item in members(value):
        if key == name:
            return item
    raise Unavailable('Feld ' + name + ' nicht gefunden')


def field_names(kind):
    return [field.name for field in kind.fields()] if is_struct(kind) else []


def read(address, size):
    return bytes(gdb.selected_inferior().read_memory(address, size))


def is_class(kind):
    if name_of(kind) == 'object.Object':
        return True
    return is_struct(kind) and any(field.is_base_class and is_class(field.type) for field in kind.fields())


def follow(value):
    """What a reference, a class or a pointer to a struct refers to."""
    kind = plain(value.type)
    if kind.code == gdb.TYPE_CODE_REF:
        return follow(value.referenced_value())
    if kind.code != gdb.TYPE_CODE_PTR or not is_struct(plain(kind.target())) or int(value) == 0:
        return complete(value)
    target = complete(value.dereference())
    if is_class(plain(target.type)):
        # The variable can have the type of a base class. An object starts with its table of
        # functions, which starts with the ClassInfo, which has the name after the initial value.
        try:
            table, = struct.unpack('<Q', read(int(value), 8))
            info, = struct.unpack('<Q', read(table, 8))
            length, start = struct.unpack('<QQ', read(info + 32, 16))
            if 0 < length < 1000:
                actual = gdb.lookup_type(read(start, length).decode())
                if is_class(plain(actual)):
                    return value.cast(actual.pointer()).dereference()
        except (gdb.error, ValueError, struct.error):
            pass
    return target


def item_at(pointer, index):
    kind = pointer.type.strip_typedefs().target()
    full = full_type(kind)
    return (pointer.cast(full.pointer()) if not kind.sizeof and full.sizeof else pointer)[index]


def is_array(kind):
    return field_names(kind) == ['length', 'ptr']


def is_table(kind):
    return field_names(kind) == ['ptr'] and name_of(kind).endswith(']')


def text_of(value):
    """Text of a D string, or None for other arrays."""
    pointer = value['ptr']
    encoding = {'char': ('utf-8', 1), 'wchar': ('utf-16-le', 2), 'dchar': ('utf-32-le', 4)}.get(
        name_of(pointer.type.strip_typedefs().target()))
    if not encoding:
        return None
    length = int(value['length'])
    if not length:
        return ''
    text = read(int(pointer), min(length, MAX_JSON) * encoding[1]).decode(encoding[0], 'replace')
    return text.rstrip('\ufffd') + ' …' if length > MAX_JSON else text


def elements(value, limit=MAX_ITEMS):
    kind = plain(value.type)
    if kind.code == gdb.TYPE_CODE_ARRAY:
        low, high = kind.range()
        return max(0, high - low + 1), (value[index] for index in range(low, min(high + 1, low + limit)))
    length = int(value['length'])
    pointer = value['ptr']
    if length:
        read(int(pointer), 1)
    return length, (item_at(pointer, index) for index in range(min(length, limit)))


def table_entries(value, item_type=None):
    """Pairs of key and value of an associative array."""
    address = int(value['ptr'])
    if not address:
        return []
    name = name_of(plain(value.type))
    depth = 0
    for start in range(len(name) - 1, -1, -1):
        depth += {']': 1, '[': -1}.get(name[start], 0)
        if not depth:
            break
    key_type, value_type = named(name[start + 1:-1]), full_type(item_type) if item_type else named(name[:start])
    count, buckets = struct.unpack('<QQ', read(address, 16))
    if count > 1 << 22:
        raise Unavailable('nicht lesbar')
    # Unknown for types that DMD does not describe completely
    alignment = value_type.alignof or 8
    offset = -(-key_type.sizeof // alignment) * alignment
    result = []
    data = read(buckets, 16 * count)
    for hash_, entry in struct.iter_unpack('<QQ', data):
        if hash_ >> 63:
            result.append((at(entry, key_type), at(entry + offset, value_type)))
    return result


def at(address, kind):
    return gdb.Value(address).cast(kind.pointer()).dereference()


def named(name):
    """Type with this name. The debug information contains classes, but not references to them."""
    kind = full_type(gdb.lookup_type(name))
    return kind.pointer() if is_class(plain(kind)) else kind


def json_kind(kind):
    """Type of the standard library or of vibe.d, or None."""
    name = name_of(kind)
    return name if name in ('std.json.JSONValue', 'vibe.data.json.Json') else None


def json_parts(value):
    """Kind of a JSON value and its content."""
    if json_kind(plain(value.type)) == 'std.json.JSONValue':
        store = complete(value['store'])
        tag = int(value['type_tag'])
        kinds = ['null', 'string', 'integer', 'integer', 'float', 'array', 'object', 'true', 'false']
        fields = [None, 'str', 'integer', 'uinteger', 'floating', 'array', 'object', None, None]
        if not 0 <= tag < len(kinds):
            raise Unavailable('nicht lesbar')
        content = complete(store[fields[tag]]) if fields[tag] else None
        if kinds[tag] == 'object' and 'isOrdered' in [key for key, _ in members(content)]:
            if int(member(content, 'isOrdered')):
                return 'ordered', member(content, 'ordered')
            content = member(content, 'unordered')
        return kinds[tag], content
    # DMD does not describe this enumeration, which is an int
    tag, = struct.unpack('<i', read(int(member(value, 'm_type').address), 4))
    kinds = ['undefined', 'null', 'bool', 'integer', 'big', 'float', 'string', 'array', 'object']
    fields = [None, None, 'm_bool', 'm_int', 'm_bigInt', 'm_float', 'm_string', 'm_array', 'm_object']
    if not 0 <= tag < len(kinds):
        raise Unavailable('nicht lesbar')
    content = member(value, fields[tag]) if fields[tag] else None
    if kinds[tag] == 'bool':
        return ('true' if int(content) else 'false'), None
    return kinds[tag], content


def json_members(kind, content, item_type):
    if kind == 'object':
        return sorted(((text_of(key), item) for key, item in table_entries(content, item_type)), key=lambda pair: pair[0])
    # Members in the order of the text
    return [(text_of(item['key']), item['value']) for item in elements(content, 1000)[1]]


def json_text(value, budget, depth=0):
    budget.take()
    if depth > 30:
        return '…'
    kind, content = json_parts(value)
    if kind == 'string':
        text = text_of(content)
        budget.take(text)
        return json.dumps(text, ensure_ascii=False)
    if kind == 'integer':
        return str(int(content))
    if kind == 'float':
        return json.dumps(float(content))
    if kind == 'big':
        return big_integer(content)
    if kind == 'array':
        length, items = elements(content, 1000)
        result = [json_text(item, budget, depth + 1) for item in items]
        return '[' + ','.join(result + ['…'] * (length > len(result))) + ']'
    if kind in ('object', 'ordered'):
        return '{' + ','.join(json.dumps(key, ensure_ascii=False) + ':' + json_text(item, budget, depth + 1)
                              for key, item in json_members(kind, content, value.type)) + '}'
    return kind


def big_integer(value):
    digits = value['data']['data']
    size = plain(digits['ptr'].type).target().sizeof * 8
    result = sum(int(digit) << size * index for index, digit in enumerate(elements(digits, 1000)[1]))
    return str(-result if value['sign'] else result)


def shorten(text, limit=MAX_TEXT):
    return text if len(text) <= limit else text[:limit] + ' …'


def describe(name, value, budget, depth=0, parents=()):
    """Name, text and fields of a value."""
    result = {'name': name}
    try:
        budget.take(name)
        fill(result, value, budget, depth, parents)
    except Unavailable as error:
        result['value'] = str(error)
    except Exception:  # Uninitialized variables contain anything
        result['value'] = 'nicht lesbar'
        result.pop('fields', None)
    budget.characters -= len(result['value'])
    return result


def fill(result, value, budget, depth, parents):
    if value.is_optimized_out:
        raise Unavailable('wegoptimiert')
    original = plain(value.type)
    value = follow(value)
    kind = plain(value.type)
    name = name_of(kind)
    if json_kind(kind):
        # Its own budget, so that one large value does not hide the others
        result['value'] = shorten(json_text(value, Budget()), MAX_JSON)
    elif is_array(kind) or kind.code == gdb.TYPE_CODE_ARRAY:
        text = text_of(value) if is_array(kind) else None
        if text is not None:
            result['value'] = json.dumps(shorten(text), ensure_ascii=False)
            return
        length, items = elements(value)
        fields = [describe('[%d]' % index, item, budget, depth + 1, parents) for index, item in enumerate(items)]
        add_items(result, fields, length, '[%s]', lambda field: field['value'], depth)
    elif is_table(kind):
        entries = table_entries(value)
        fields = [describe('[%s]' % describe('', key, budget, MAX_DEPTH)['value'], item, budget, depth + 1, parents)
                  for key, item in entries[:MAX_ITEMS]]
        fields.sort(key=lambda field: field['name'])
        add_items(result, fields, len(entries), '[%s]', lambda field: field['name'][1:-1] + ': ' + field['value'], depth)
    elif is_struct(kind) and field_names(kind) != ['ptr', 'funcptr']:
        address = int(value.address) if value.address is not None else 0
        result['value'] = name
        # A struct and its first field have the same address
        if (address, name) in parents:
            result['value'] += ' (siehe oben)'
        elif depth < MAX_DEPTH:
            fields = [describe(key, item, budget, depth + 1, parents + ((address, name),))
                      for key, item in members(value)]
            if fields:
                result['fields'] = fields
    elif name in ('char', 'wchar', 'dchar'):
        code = int(value)
        result['value'] = repr(chr(code)) if 32 <= code < 0xd800 and (name != 'char' or code < 127) else '0x%x' % code
    elif kind.code == gdb.TYPE_CODE_ENUM and not kind.sizeof:
        result['value'] = name + ' (Wert fehlt in den Debug-Daten)'
    elif original.code == gdb.TYPE_CODE_PTR and int(value) == 0:
        result['value'] = 'null'
    else:
        result['value'] = shorten(value.format_string(max_elements=200))


def add_items(result, fields, length, pattern, text, depth):
    """Simple elements are shown in one line, others below of each other."""
    if any('fields' in field for field in fields):
        result['value'] = '1 Element' if length == 1 else '%d Elemente' % length
        result['fields'] = fields
        if length > len(fields):
            fields.append({'name': '…', 'value': '%d weitere' % (length - len(fields))})
    else:
        result['value'] = shorten(pattern % ', '.join([text(field) for field in fields] + ['…'] * (length > len(fields))))


def symbols(frame):
    """Variables of the frame. Inner ones hide outer ones with the same name."""
    try:
        block = frame.block()
    except RuntimeError:
        return  # No debug information
    known = set()
    while block and not block.is_global and not block.is_static:
        for symbol in block:
            if (symbol.is_variable or symbol.is_argument) and symbol.name not in known:
                known.add(symbol.name)
                yield symbol, block
        if block.function:
            break
        block = block.superblock


def value_of(frame, symbol, block):
    return frame.read_var(symbol) if symbol.is_argument else frame.read_var(symbol, block)


def resolve(path):
    frame = gdb.selected_frame()
    steps = list(PATH.finditer(path))
    if not steps or ''.join(step[0] for step in steps) != path or not steps[0][1] or path[0] == '.':
        raise Unavailable('ungültiger Ausdruck')
    value = find(frame, steps[0][1])
    for step in steps[1:]:
        value = enter(follow(value), step)
    return value


def find(frame, name):
    this = None
    for symbol, block in symbols(frame):
        if symbol.name == name:
            return value_of(frame, symbol, block)
        if symbol.name == 'this':
            this = value_of(frame, symbol, block)
    if this is not None:
        for key, item in members(follow(this)):
            if key == name:
                return item
    try:
        return gdb.parse_and_eval(name)
    except gdb.error:
        # Variables of the module have its name in front
        module = (frame.name() or '').split('(')[0].split('.')
        for length in range(len(module) - 1, 0, -1):
            try:
                return gdb.parse_and_eval('.'.join(module[:length] + [name]))
            except gdb.error:
                pass
    raise Unavailable('hier nicht verfügbar')


def enter(value, step):
    kind = plain(value.type)
    name, index, key = step[1], step[2], step[3]
    if json_kind(kind):
        tag, content = json_parts(value)
        if key is not None and tag in ('object', 'ordered'):
            for label, item in json_members(tag, content, value.type):
                if label == key:
                    return item
        elif index is not None and tag == 'array' and int(index) < int(content['length']):
            return item_at(content['ptr'], int(index))
        raise Unavailable('hier nicht verfügbar')
    if name is not None:
        if is_struct(kind):
            return member(value, name)
        raise Unavailable('Feld ' + name + ' nicht gefunden')
    if is_table(kind):
        for label, item in table_entries(value):
            if index is not None and plain(label.type).code != gdb.TYPE_CODE_STRUCT and int(label) == int(index):
                return item
            if key is not None and is_array(plain(label.type)) and text_of(label) == key:
                return item
        raise Unavailable('Schlüssel nicht vorhanden')
    if index is not None and is_array(kind) and int(index) < int(value['length']):
        return item_at(value['ptr'], int(index))
    if index is not None and kind.code == gdb.TYPE_CODE_ARRAY and kind.range()[0] <= int(index) <= kind.range()[1]:
        return value[int(index)]
    raise Unavailable('Element nicht vorhanden')


def guarded(name, budget, read_value):
    try:
        return describe(name, read_value(), budget)
    except Unavailable as error:
        return {'name': name, 'value': str(error), 'error': '1'}
    except Exception:
        return {'name': name, 'value': 'nicht lesbar', 'error': '1'}


class Variables(gdb.MICommand):
    def invoke(self, arguments):
        budget = Budget()
        frame = gdb.selected_frame()
        found = [(symbol, block) for symbol, block in symbols(frame) if not symbol.name.startswith('__')]
        return {'variables': [guarded(symbol.name, budget, lambda: value_of(frame, symbol, block))
                              for symbol, block in found[:200]]}


class Watch(gdb.MICommand):
    def invoke(self, arguments):
        budget = Budget()
        return {'variables': [guarded(path, budget, lambda: resolve(path)) for path in arguments]}


Variables('-studio-variables')
Watch('-studio-watch')
