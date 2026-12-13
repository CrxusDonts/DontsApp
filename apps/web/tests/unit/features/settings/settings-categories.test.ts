import { expect, it } from 'vitest';
import { settingsCategories } from '../../../../src/features/settings/settings-categories';
import { initialSettingsSection, parseSettingsSearch } from '../../../../src/features/settings/settings-search';

it('offers the nine categories in order', () => {
  expect(settingsCategories.map(category => category.label)).toEqual([
    '个人资料',
    '通用',
    'Agent',
    '模型服务',
    '数据管理',
    '连接与授权',
    '设备与会话',
    '回收站',
    '快捷键',
  ]);
});

it('keeps profile and Agent deep links available', () => {
  expect(parseSettingsSearch({ section: 'profile' }).section).toBe('profile');
  expect(initialSettingsSection('profile')).toBe('个人资料');
  for (const section of ['agent', 'models', 'connections'] as const) {
    expect(parseSettingsSearch({ section }).section).toBe(section);
    expect(initialSettingsSection(section)).not.toBe('通用');
  }
});
