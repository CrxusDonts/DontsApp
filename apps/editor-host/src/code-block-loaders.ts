import type { Node as ProseMirrorNode } from '@tiptap/pm/model';
import { PluginKey } from '@tiptap/pm/state';
import { Decoration, DecorationSet } from '@tiptap/pm/view';
import type { NativeMindMapInstance, NativeMindMapMountOptions } from './mindmap-entry';

export type SyntaxNode = { value?: string; children?: SyntaxNode[]; properties?: { className?: string[] } };
export type SyntaxApi = {
  highlighter: {
    registered: (language: string) => boolean;
    highlight: (language: string, source: string) => { children: SyntaxNode[] };
  };
  normalize: (value: unknown) => string;
  languages: readonly { value: string; label: string }[];
};

declare global {
  interface Window {
    dontsappCodeSyntax?: SyntaxApi;
    dontsappMermaidRender?: (source: string) => Promise<string>;
    dontsappMindMapMount?: (container: HTMLElement, options: NativeMindMapMountOptions) => NativeMindMapInstance;
  }
}

export const syntaxKey = new PluginKey('dontsappCodeSyntax');

let syntaxLoading: Promise<SyntaxApi> | undefined;
let mermaidLoading: Promise<(source: string) => Promise<string>> | undefined;
let mindmapLoading:
  | Promise<(container: HTMLElement, options: NativeMindMapMountOptions) => NativeMindMapInstance>
  | undefined;

function loadScript(name: 'syntax' | 'mermaid' | 'mindmap'): Promise<void> {
  return new Promise((resolve, reject) => {
    const script = document.createElement('script');
    script.src = new URL(`${name}.js`, document.baseURI).href;
    script.onload = () => resolve();
    script.onerror = () => {
      script.remove();
      reject(new Error(`${name} unavailable`));
    };
    document.head.append(script);
  });
}

export function loadSyntaxApi(): Promise<SyntaxApi> {
  if (window.dontsappCodeSyntax) return Promise.resolve(window.dontsappCodeSyntax);
  syntaxLoading ??= loadScript('syntax')
    .then(() => {
      if (!window.dontsappCodeSyntax) throw new Error('syntax unavailable');
      return window.dontsappCodeSyntax;
    })
    .catch(error => {
      syntaxLoading = undefined;
      throw error;
    });
  return syntaxLoading;
}

export function loadMermaidRenderer(): Promise<(source: string) => Promise<string>> {
  if (window.dontsappMermaidRender) return Promise.resolve(window.dontsappMermaidRender);
  mermaidLoading ??= loadScript('mermaid')
    .then(() => {
      if (!window.dontsappMermaidRender) throw new Error('mermaid unavailable');
      return window.dontsappMermaidRender;
    })
    .catch(error => {
      mermaidLoading = undefined;
      throw error;
    });
  return mermaidLoading;
}

export function loadMindMapMount(): Promise<
  (container: HTMLElement, options: NativeMindMapMountOptions) => NativeMindMapInstance
> {
  if (window.dontsappMindMapMount) return Promise.resolve(window.dontsappMindMapMount);
  mindmapLoading ??= loadScript('mindmap')
    .then(() => {
      if (!window.dontsappMindMapMount) throw new Error('mindmap unavailable');
      return window.dontsappMindMapMount;
    })
    .catch(error => {
      mindmapLoading = undefined;
      throw error;
    });
  return mindmapLoading;
}

export function buildHighlightedDecorations(doc: ProseMirrorNode): DecorationSet {
  const languageApi = window.dontsappCodeSyntax;
  if (!languageApi) return DecorationSet.empty;
  const decorations: Decoration[] = [];
  doc.descendants((node, position) => {
    if (node.type.name !== 'codeBlock') return true;
    const language = languageApi.normalize(node.attrs.language);
    if (!language || !languageApi.highlighter.registered(language)) return false;
    try {
      const tree = languageApi.highlighter.highlight(language, node.textContent);
      let offset = position + 1;
      function walk(items: SyntaxNode[], inherited: string[]): void {
        for (const item of items) {
          const classes = [
            ...inherited,
            ...(Array.isArray(item.properties?.className) ? item.properties.className : []),
          ];
          if (item.children) walk(item.children, classes);
          else if (typeof item.value === 'string') {
            const end = offset + item.value.length;
            if (classes.length && end > offset)
              decorations.push(Decoration.inline(offset, end, { class: classes.join(' ') }));
            offset = end;
          }
        }
      }
      walk(tree.children, []);
    } catch {
      /* Unknown grammar stays plain text. */
    }
    return false;
  });
  return DecorationSet.create(doc, decorations);
}
