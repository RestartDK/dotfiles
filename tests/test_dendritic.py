import unittest

from dendritic import violations


class ModuleBoundaries(unittest.TestCase):
    def errors(self, source, path='feature.nix'):
        return [message for _, message in violations(path, source.encode())]

    def test_feature(self):
        self.assertEqual(self.errors('_: { flake.modules.nixos.example = {}; }'), [])
        self.assertEqual(self.errors('''
            { config, ... }: let other = config.flake.modules.nixos.other; in {
              # import ./ignored.nix
              flake.modules.nixos.example = {
                imports = [ other ];
                script = "extraSpecialArgs = import ./ignored.nix";
              };
              perSystem = { pkgs, ... }: { checks.example = import ../tests/example.nix { inherit pkgs; }; };
            }
        '''), [])

    def test_hidden_helper(self):
        for path in ('_helper.nix', 'hosts/_shared/runtime.nix', 'theme/_palettes/new.nix'):
            with self.subTest(path=path):
                self.assertIn('import-tree skips', self.errors('{}', path)[0])

    def test_local_imports(self):
        for body in ('x = import ./bad.nix;', 'imports = [ ./bad ];',
                     'x = builtins.import (./bad);', 'imports = [ ../modules/bad.nix ];',
                     'x = "${import ./bad.nix}";'):
            with self.subTest(body=body):
                self.assertIn('module option', self.errors('{' + body + '}')[0])

    def test_argument_bridges(self):
        for body in ('inherit specialArgs;', 'inherit (args) extraSpecialArgs;',
                     'home."extraSpecialArgs".x = x;', 'specialArgs = {};'):
            with self.subTest(body=body):
                errors = self.errors('{' + body + '}', 'home-manager.nix')
                self.assertTrue(any('specialArgs' in message for message in errors), errors)

    def test_shape_and_parse_errors(self):
        for source in ('pkgs: [ pkgs.jq ]', '{ lib }: name: {}', 'let x = 1; in x',
                       '{ pkgs, ... }: { services.openssh.enable = true; }'):
            self.assertIn('top-level module', self.errors(source)[0])
        self.assertIn('cannot parse', self.errors('{ x = ; }')[0])


if __name__ == '__main__':
    unittest.main()
