import { useEffect, useState } from 'react';

const OFFSET = 90;

interface SettingsHeading {
  id: string;
  value: string;
  getNode: () => HTMLElement;
}

// Give anchors near the bottom distinct, reachable scroll positions.
export function getSettingsScrollTargets(positions: number[], maxScroll: number): number[] {
  const targets = positions.map((position) => Math.min(maxScroll, Math.max(0, position)));
  const firstClamped = positions.findIndex((position) => position >= maxScroll);

  if (firstClamped !== -1) {
    const count = targets.length - firstClamped;
    const previous = targets[firstClamped - 1] ?? 0;
    const gap = Math.min(OFFSET, (maxScroll - previous) / count);

    for (let index = firstClamped; index < targets.length; index += 1) {
      targets[index] = maxScroll - gap * (targets.length - 1 - index);
    }
  }

  return targets;
}

export function getActiveSettingsSection(targets: number[], scrollTop: number): number {
  return targets.reduce((active, target, index) => {
    if (active === -1 || Math.abs(target - scrollTop) <= Math.abs(targets[active] - scrollTop)) {
      return index;
    }
    return active;
  }, -1);
}

function getTargets(headings: SettingsHeading[]) {
  const root = document.scrollingElement ?? document.documentElement;
  const maxScroll = Math.max(0, root.scrollHeight - root.clientHeight);
  const positions = headings.map(
    (heading) => heading.getNode().getBoundingClientRect().top + window.scrollY - OFFSET,
  );

  return getSettingsScrollTargets(positions, maxScroll);
}

export function useSettingsScrollSpy() {
  const [data, setData] = useState<SettingsHeading[]>([]);
  const [active, setActive] = useState(-1);

  useEffect(() => {
    const headings = Array.from(document.querySelectorAll<HTMLElement>('[data-settings-anchor]')).map((node) => ({
      id: node.id,
      value: node.dataset.label ?? '',
      getNode: () => node,
    }));

    const update = () => {
      setActive(getActiveSettingsSection(getTargets(headings), window.scrollY));
    };

    const frame = window.requestAnimationFrame(() => {
      setData(headings);
      update();
    });

    window.addEventListener('scroll', update, { passive: true });
    window.addEventListener('resize', update);

    const observer = new ResizeObserver(update);
    observer.observe(document.body);
    headings.forEach((heading) => observer.observe(heading.getNode()));

    return () => {
      window.removeEventListener('scroll', update);
      window.removeEventListener('resize', update);
      window.cancelAnimationFrame(frame);
      observer.disconnect();
    };
  }, []);

  const scrollToSection = (index: number) => {
    const target = getTargets(data)[index];
    if (target === undefined) return;

    if (Math.abs(window.scrollY - target) < 1) {
      setActive(index);
    } else {
      window.scrollTo({ top: target, behavior: 'smooth' });
    }
  };

  return { data, active, scrollToSection };
}
