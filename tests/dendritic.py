import os
import sys
from pathlib import Path

import tree_sitter_nix
from tree_sitter import Language, Parser

PARSER = Parser(Language(tree_sitter_nix.language()))

# Paths are relative to modules/. Never exempt an entire directory.
EXCEPTIONS = {
    'hosts/dkumlin-framework/_hardware-configuration.nix',
    'hosts/srv-nana/_hardware-configuration.nix',
    'hosts/srv-hatchi/_hardware-configuration.nix',
    'hosts/srv-hatchi/_physical-platform.nix',
    'hosts/srv-hatchi/_disk-layout.nix',
    'shell/_starship-settings.nix',
    'theme/_palettes/catppuccin-latte.nix',
    'theme/_palettes/catppuccin-mocha.nix',
    'theme/_palettes/tokyo-day.nix',
    'theme/_palettes/tokyo-dark.nix',
    'auto-upgrade/_script.nix',
    'deploy/_vps/flake.nix',  # Independent deploy-rs entry point.
}

# Existing Home Manager network bridges only, not blanket file exemptions.
BRIDGES = {
    'home-manager.nix': b'extraSpecialArgs.network = private;',
    'hosts/srv-hatchi/foundation.nix': b'extraSpecialArgs = { inherit network; };',
}


def nodes(node):
    yield node
    for child in node.named_children:
        yield from nodes(child)


def module_body(node):
    function = False
    while node.type in ('function_expression', 'let_expression', 'parenthesized_expression'):
        if node.type == 'function_expression':
            if function:
                return False
            function = True
        node = node.child_by_field_name('body') or node.child_by_field_name('expression')
    if node.type not in ('attrset_expression', 'rec_attrset_expression'):
        return False
    # Lower-level options belong under flake.modules, not at the module root.
    for bindings in node.named_children:
        if bindings.type != 'binding_set':
            continue
        for binding in bindings.named_children:
            attrs = binding.child_by_field_name('attrpath')
            if attrs and attrs.named_children[0].text in (
                b'services', b'programs', b'systemd', b'home', b'environment', b'boot',
            ):
                return False
    return True


def imports_path(node):
    parent = node.parent
    while parent.type == 'parenthesized_expression':
        parent = parent.parent
    if parent.type == 'apply_expression':
        if parent.child_by_field_name('function').text in (b'import', b'builtins.import'):
            return True
    while parent.type not in ('binding', 'source_code'):
        parent = parent.parent
    return parent.type == 'binding' and parent.child_by_field_name('attrpath').text.split(b'.')[-1] in (
        b'imports', b'modules', b'"imports"', b'"modules"',
    )


def violations(path, source):
    root = PARSER.parse(source).root_node
    if root.has_error:
        problem = next((n for n in nodes(root) if n.is_error or n.is_missing), root)
        yield problem, 'cannot parse Nix module'
        return
    if path not in EXCEPTIONS:
        if any(part.startswith('_') for part in Path(path).parts):
            yield root, 'import-tree skips this path; make it a feature module'
        if not module_body(root.child_by_field_name('expression')):
            yield root, 'expected a top-level module, not a standalone helper'

    for node in nodes(root):
        if node.type in ('binding', 'inherit', 'inherit_from'):
            attrs = node.child_by_field_name('attrpath') or node.child_by_field_name('attrs')
            if any(a.text.strip(b'"') in (b'specialArgs', b'extraSpecialArgs') for a in attrs.named_children):
                if node.text != BRIDGES.get(path):
                    yield node, 'pass configuration through module options, not specialArgs'
        if node.type == 'path_expression':
            target = os.path.normpath(os.path.join('modules', os.path.dirname(path), node.text.decode()))
            if not target.startswith('modules/') or target.removeprefix('modules/') in EXCEPTIONS:
                continue
            if target.endswith('.nix') or imports_path(node):
                yield node, 'use a module option instead of a local module path'


def main(root, files):
    if not root.is_dir():
        sys.exit(f'Missing module directory: {root}')
    failed = False
    for file in map(Path, files) if files else sorted(root.rglob('*.nix')):
        path = file.absolute().relative_to(root.absolute()).as_posix()
        for node, message in violations(path, file.read_bytes()):
            print(f'{file}:{node.start_point.row + 1}: {message}', file=sys.stderr)
            failed = True
    return int(failed)


if __name__ == '__main__':
    sys.exit(main(Path(sys.argv[1] if len(sys.argv) > 1 else 'modules'), sys.argv[2:]))
