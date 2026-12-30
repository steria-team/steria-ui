
class Pages{
  String get home => '/home';
  String get settings => '/settings';
  String get favorites => '/favorites';
  String get error => '/fail';
  String get house => '/house';
}

var pages = Pages();


String pageNameByIndex(int index){
  var page = pages.error;

  if (index == 0){
    page = pages.home;
  }else if(index == 1){
    page = pages.favorites;
  }else if(index == 2){
    page = pages.settings;
  }

  return page;
}