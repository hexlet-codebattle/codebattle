import assert from 'node:assert/strict';
import test from 'node:test';

import {
  getSettingsScrollTargets,
  getActiveSettingsSection,
} from '../src/features/settings/useSettingsScrollSpy.ts';

test('preserves reachable section positions', () => {
  assert.deepEqual(
    getSettingsScrollTargets([0, 300, 600], 900),
    [0, 300, 600],
  );
});

test('final sections receive distinct reachable positions', () => {
  assert.deepEqual(
    getSettingsScrollTargets([0, 400, 1100, 1400], 1000),
    [0, 400, 910, 1000],
  );
});

test('API tokens can become active near the bottom', () => {
  const targets = getSettingsScrollTargets([0, 400, 1100, 1400], 1000);
  assert.equal(getActiveSettingsSection(targets, 910), 2);
});

test('Danger zone becomes active at the bottom', () => {
  const targets = getSettingsScrollTargets([0, 400, 1100, 1400], 1000);
  assert.equal(getActiveSettingsSection(targets, 1000), 3);
});

test('earlier sections remain selectable', () => {
  const targets = getSettingsScrollTargets([0, 400, 1100, 1400], 1000);
  assert.equal(getActiveSettingsSection(targets, 400), 1);
  assert.equal(getActiveSettingsSection(targets, 0), 0);
});

test('handles empty settings anchors', () => {
  assert.equal(getActiveSettingsSection([], 0), -1);
});

test('handles limited remaining scroll space', () => {
  const targets = getSettingsScrollTargets([0, 990, 1100, 1400], 1000);
  assert.deepEqual(targets, [0, 990, 995, 1000]);
});
