import neostandard, { plugins } from 'neostandard'

// Muya has its own configuration in `packages/muya`.
export default [
  { ignores: ['**/dist/**', 'packages/muya/**', 'packages/macos/build/**'] },
  ...neostandard({ ts: true }),
  {
    plugins: { '@stylistic': plugins['@stylistic'] },
    rules: {
      'no-void': 'off',
      '@stylistic/space-before-function-paren': ['error', { anonymous: 'never', named: 'never', asyncArrow: 'never', catch: 'always' }]
    }
  }
]
