<script lang="ts">
  import { DRAG_GAP } from '#lib/harrbor/drag-between.ts';
  import { getAssetUrls } from '#lib/utils.ts';
  import { AssetTypeEnum, type AssetResponseDto, type SharedLinkResponseDto } from '@immich/sdk';

  interface Props {
    previous?: AssetResponseDto | null;
    next?: AssetResponseDto | null;
    sharedLink?: SharedLinkResponseDto;
  }

  /** The pictures to the left and right of the one being dragged. */
  let { previous, next, sharedLink }: Props = $props();

  const pictures = $derived(
    [
      { side: 'previous', asset: previous, left: `calc(-100% - ${DRAG_GAP}px)` },
      { side: 'next', asset: next, left: `calc(100% + ${DRAG_GAP}px)` },
    ].filter(({ asset }) => asset),
  );
  const previewOf = (asset: AssetResponseDto) =>
    asset.type === AssetTypeEnum.Video
      ? getAssetUrls(asset, sharedLink).thumbnail
      : getAssetUrls(asset, sharedLink).preview;
</script>

{#each pictures as { side, asset, left } (side)}
  <img
    src={previewOf(asset!)}
    alt=""
    data-testid="drag-{side}"
    class="pointer-events-none absolute top-0 size-full object-contain"
    style:left
  />
{/each}
