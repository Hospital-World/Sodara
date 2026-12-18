"""Write only the mounted installer's Finder metadata."""
from pathlib import Path
import sys
from mac_alias import Alias
from ds_store import DSStore

root = Path(sys.argv[1])
bg = root / '.background' / 'Sodara.tiff'
alias = Alias.for_file(str(bg))
alias.volume.posix_path = '/Volumes/' + sys.argv[2]
with DSStore.open(str(root / '.DS_Store'), 'w+') as db:
    db['.']['vSrn'] = ('long', 1)
    db['.']['icvl'] = ('type', b'icnv')
    db['.']['bwsp'] = dict(ShowStatusBar=False, ShowPathbar=False, ShowSidebar=False,
                           ShowToolbar=False, ShowTabView=False, ContainerShowSidebar=False,
                           WindowBounds='{{220, 140}, {700, 480}}', PreviewPaneVisibility=False, SidebarWidth=180)
    db['.']['icvp'] = dict(viewOptionsVersion=1, backgroundType=2,
                           backgroundColorBlue=1., backgroundColorRed=1., backgroundColorGreen=1.,
                           backgroundImageAlias=alias.to_bytes(), gridOffsetX=0., gridOffsetY=0.,
                           gridSpacing=100., iconSize=84., textSize=13., showIconPreview=False,
                           showItemInfo=False, labelOnBottom=True, arrangeBy='none',
                           scrollPositionX=0., scrollPositionY=0.)
    db['Sodara.app']['Iloc'] = (186,213)
    db['Applications']['Iloc'] = (514,213)
    db['首次安装说明.rtf']['Iloc'] = (119,375)
